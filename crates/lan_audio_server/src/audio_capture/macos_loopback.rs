//! System audio via the bundled, consent-gated ScreenCaptureKit helper.
use std::path::PathBuf;
use std::process::Stdio;
use std::time::Duration;

use async_trait::async_trait;
use tokio::io::{AsyncBufReadExt, AsyncReadExt, BufReader};
use tokio::process::{Child, ChildStdout, Command};
use tokio::task::JoinHandle;
use tokio::time::timeout;

use super::pcm_accumulator::compute_peak_rms;
use super::{
    now_ms, AudioCaptureSource, AudioFormat, AudioFrame, CaptureError, CaptureSourceState,
    PacketKind,
};

const HELPER_NAME: &str = "lan-audio-macos-capture";
const STATUS_PREFIX: &str = "LAN_AUDIO_MACOS_V1 ";

#[derive(Debug)]
struct Running {
    child: Child,
    pcm: ChildStdout,
    logs: JoinHandle<()>,
}

impl Drop for Running {
    fn drop(&mut self) {
        self.logs.abort();
        // Command::kill_on_drop also handles dropped sources and cancelled stop calls.
    }
}

#[derive(Debug)]
pub struct MacosLoopbackCapture {
    format: AudioFormat,
    state: CaptureSourceState,
    running: Option<Running>,
    frame_bytes: Vec<u8>,
    offset: usize,
}

impl MacosLoopbackCapture {
    pub fn new_default_output(format: AudioFormat) -> Result<Self, CaptureError> {
        if !matches!(format.sample_rate_hz, 8_000 | 16_000 | 24_000 | 48_000)
            || !matches!(format.channels, 1 | 2)
            || !(1..=1_000).contains(&format.frame_duration_ms)
        {
            return Err(CaptureError::UnsupportedMixFormat(
                "macOS ScreenCaptureKit needs mono/stereo 8/16/24/48 kHz f32 PCM and a 1–1000 ms frame"
                    .to_owned(),
            ));
        }
        Ok(Self {
            format,
            state: CaptureSourceState::Created,
            running: None,
            frame_bytes: vec![0; format.total_samples_per_frame() * 4],
            offset: 0,
        })
    }

    fn helper_path() -> Result<PathBuf, CaptureError> {
        let path = if let Some(path) = std::env::var_os("LAN_AUDIO_MACOS_CAPTURE_HELPER") {
            PathBuf::from(path)
        } else {
            std::env::current_exe()
                .map_err(|err| CaptureError::StartFailed(err.to_string()))?
                .with_file_name(HELPER_NAME)
        };
        if !path.is_absolute() || !path.is_file() {
            return Err(CaptureError::StartFailed(format!(
                "macOS capture helper missing: {}. Install a macOS LAN Audio package that includes {HELPER_NAME}",
                path.display()
            )));
        }
        Ok(path)
    }

    async fn launch(format: AudioFormat) -> Result<Running, CaptureError> {
        let path = Self::helper_path()?;
        let mut child = Command::new(&path)
            .arg(format.sample_rate_hz.to_string())
            .arg(format.channels.to_string())
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .kill_on_drop(true)
            .spawn()
            .map_err(|err| {
                CaptureError::StartFailed(format!("cannot launch {}: {err}", path.display()))
            })?;
        let pcm = child
            .stdout
            .take()
            .ok_or_else(|| CaptureError::StartFailed("macOS helper has no audio pipe".into()))?;
        let stderr = child.stderr.take().ok_or_else(|| {
            CaptureError::StartFailed("macOS helper has no diagnostics pipe".into())
        })?;
        let mut lines = BufReader::new(stderr).lines();
        timeout(Duration::from_secs(60), async {
            while let Some(line) = lines
                .next_line()
                .await
                .map_err(|err| CaptureError::StartFailed(err.to_string()))?
            {
                match line.strip_prefix(STATUS_PREFIX) {
                    Some("READY") => return Ok(()),
                    Some(other) => {
                        return Err(CaptureError::StartFailed(
                            other.strip_prefix("ERROR ").unwrap_or(other).to_owned(),
                        ))
                    }
                    None => tracing::debug!(message = %line, "macOS capture helper startup"),
                }
            }
            Err(CaptureError::StartFailed(
                "macOS helper exited before capture started".into(),
            ))
        })
        .await
        .map_err(|_| {
            CaptureError::StartFailed(
                "macOS helper did not start; check Screen Recording permission in System Settings"
                    .into(),
            )
        })??;
        let logs = tokio::spawn(async move {
            while let Ok(Some(line)) = lines.next_line().await {
                if let Some(message) = line.strip_prefix("LAN_AUDIO_MACOS_V1 ERROR ") {
                    tracing::warn!(%message, "macOS system audio capture failed");
                }
            }
        });
        Ok(Running { child, pcm, logs })
    }

    fn decode_samples(bytes: &[u8]) -> Vec<f32> {
        bytes
            .chunks_exact(4)
            .map(|word| {
                let value = f32::from_le_bytes([word[0], word[1], word[2], word[3]]);
                if value.is_finite() {
                    value.clamp(-1.0, 1.0)
                } else {
                    0.0
                }
            })
            .collect()
    }
}

#[async_trait]
impl AudioCaptureSource for MacosLoopbackCapture {
    async fn start(&mut self) -> Result<(), CaptureError> {
        if self.running.is_some() {
            return Ok(());
        }
        self.offset = 0;
        match Self::launch(self.format).await {
            Ok(running) => {
                self.running = Some(running);
                self.state = CaptureSourceState::Started;
                Ok(())
            }
            Err(err) => {
                self.state = CaptureSourceState::Failed;
                Err(err)
            }
        }
    }

    async fn read_frame(&mut self) -> Result<AudioFrame, CaptureError> {
        let running = self.running.as_mut().ok_or(CaptureError::NotStarted)?;
        while self.offset < self.frame_bytes.len() {
            // Unlike read_exact(), read() can safely be cancelled by a select/timeout.
            // Keep offset in self because caller-side cancellation may follow a short read.
            match running.pcm.read(&mut self.frame_bytes[self.offset..]).await {
                Ok(0) => {
                    self.running = None;
                    self.state = CaptureSourceState::Failed;
                    return Err(CaptureError::ReadBufferFailed(
                        "macOS capture helper closed its audio pipe; see server logs".into(),
                    ));
                }
                Ok(n) => self.offset += n,
                Err(err) => {
                    self.running = None;
                    self.state = CaptureSourceState::Failed;
                    return Err(CaptureError::ReadBufferFailed(err.to_string()));
                }
            }
        }
        self.offset = 0;
        let samples = Self::decode_samples(&self.frame_bytes);
        let (peak, rms) = compute_peak_rms(&samples);
        let silent = peak == 0.0;
        AudioFrame::new_with_meta(
            now_ms(),
            self.format,
            samples,
            silent,
            None,
            if silent {
                PacketKind::SilentPacket
            } else {
                PacketKind::AudioPacket
            },
            peak,
            rms,
        )
    }

    async fn stop(&mut self) -> Result<(), CaptureError> {
        self.offset = 0;
        self.state = CaptureSourceState::Stopped;
        if let Some(mut running) = self.running.take() {
            running
                .child
                .kill()
                .await
                .map_err(|err| CaptureError::ReadBufferFailed(err.to_string()))?;
        }
        Ok(())
    }

    fn format(&self) -> AudioFormat {
        self.format
    }

    fn state(&self) -> CaptureSourceState {
        self.state
    }

    fn source_name(&self) -> &'static str {
        "macos_loopback"
    }

    fn device_name(&self) -> Option<String> {
        Some("ScreenCaptureKit system audio".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn decode_clamps_and_removes_nonfinite_samples() {
        let samples = [0.25, -2.0, f32::INFINITY, f32::NAN, 2.0];
        let bytes: Vec<_> = samples.into_iter().flat_map(f32::to_le_bytes).collect();
        assert_eq!(
            MacosLoopbackCapture::decode_samples(&bytes),
            [0.25, -1.0, 0.0, 0.0, 1.0]
        );
    }

    #[test]
    fn invalid_channels_are_rejected_before_launch() {
        let format = AudioFormat {
            channels: 4,
            ..AudioFormat::default()
        };
        assert!(matches!(
            MacosLoopbackCapture::new_default_output(format),
            Err(CaptureError::UnsupportedMixFormat(_))
        ));
    }
}

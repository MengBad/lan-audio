//! Linux system-output capture over the PulseAudio protocol (including PipeWire Pulse).
//! All libpulse objects live on a dedicated worker; the async service receives
//! complete PCM frames over a bounded channel.

use std::cell::{Cell, RefCell};
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use async_trait::async_trait;
use libpulse_binding as pulse;
use pulse::callbacks::ListResult;
use pulse::context::{self, Context};
use pulse::def::BufferAttr;
use pulse::mainloop::standard::{IterateResult, Mainloop};
use pulse::operation::{Operation, State as OperationState};
use pulse::sample;
use pulse::stream::{self, PeekResult, Stream};
use tokio::sync::{mpsc, oneshot};
use tokio::time::timeout;

use super::pcm_accumulator::compute_peak_rms;
use super::{
    now_ms, AudioCaptureSource, AudioFormat, AudioFrame, CaptureError, CaptureSourceState,
    PacketKind, SampleFormat,
};

const START_TIMEOUT: Duration = Duration::from_secs(5);
const FRAME_TIMEOUT: Duration = Duration::from_secs(2);
const STOP_TIMEOUT: Duration = Duration::from_secs(2);
const EVENT_IDLE_WAIT: Duration = Duration::from_millis(3);
const FRAME_QUEUE_LEN: usize = 8;
const SAMPLE_BYTES: usize = std::mem::size_of::<f32>();

pub struct LinuxLoopbackCapture {
    format: AudioFormat,
    state: CaptureSourceState,
    monitor_name: Option<String>,
    worker: Option<CaptureWorker>,
    frames: Option<mpsc::Receiver<AudioFrame>>,
    worker_error: Arc<Mutex<Option<CaptureError>>>,
}

impl LinuxLoopbackCapture {
    pub fn new_default_output(format: AudioFormat) -> Result<Self, CaptureError> {
        if format.sample_rate_hz != 48_000
            || format.channels != 2
            || format.sample_format != SampleFormat::F32
            || !(5..=20).contains(&format.frame_duration_ms)
        {
            return Err(CaptureError::UnsupportedMixFormat(
                "Linux loopback requires 48 kHz stereo f32 and 5–20 ms frames".into(),
            ));
        }
        Ok(Self {
            format,
            state: CaptureSourceState::Created,
            monitor_name: None,
            worker: None,
            frames: None,
            worker_error: Arc::default(),
        })
    }
}

struct CaptureWorker {
    stop: Arc<AtomicBool>,
    handle: Option<JoinHandle<()>>,
}

impl CaptureWorker {
    fn request_stop(&self) {
        self.stop.store(true, Ordering::Release);
        if let Some(handle) = &self.handle {
            handle.thread().unpark();
        }
    }

    async fn close(mut self) -> Result<(), CaptureError> {
        self.request_stop();
        if let Some(handle) = self.handle.take() {
            let joined = timeout(
                STOP_TIMEOUT,
                tokio::task::spawn_blocking(move || handle.join()),
            )
            .await
            .map_err(|_| CaptureError::ReadBufferFailed("Linux capture stop timed out".into()))?
            .map_err(|error| CaptureError::ReadBufferFailed(error.to_string()))?;
            joined.map_err(|_| {
                CaptureError::ReadBufferFailed("Linux capture worker panicked".into())
            })?;
        }
        Ok(())
    }
}

impl Drop for CaptureWorker {
    fn drop(&mut self) {
        self.request_stop();
    }
}

#[async_trait]
impl AudioCaptureSource for LinuxLoopbackCapture {
    async fn start(&mut self) -> Result<(), CaptureError> {
        if self.state == CaptureSourceState::Started {
            return Ok(());
        }

        self.worker.take();
        self.frames.take();
        self.monitor_name.take();
        self.worker_error = Arc::default();
        let worker_error = Arc::clone(&self.worker_error);
        let format = self.format;
        let stop = Arc::new(AtomicBool::new(false));
        let worker_stop = Arc::clone(&stop);
        let (startup_tx, startup_rx) = oneshot::channel();
        let (frame_tx, frame_rx) = mpsc::channel(FRAME_QUEUE_LEN);
        let handle = thread::Builder::new()
            .name("lan-audio-linux-monitor".into())
            .spawn(move || {
                let mut startup = Some(startup_tx);
                let result = capture_monitor(format, &worker_stop, &frame_tx, &mut startup);
                if let Err(error) = result {
                    if let Some(tx) = startup.take() {
                        let _ = tx.send(Err(error));
                    } else if let Ok(mut state) = worker_error.lock() {
                        *state = Some(error);
                    }
                }
            })
            .map_err(|error| {
                self.state = CaptureSourceState::Failed;
                CaptureError::StartFailed(format!("Linux capture worker: {error}"))
            })?;
        let worker = CaptureWorker {
            stop,
            handle: Some(handle),
        };

        let startup = match timeout(START_TIMEOUT, startup_rx).await {
            Ok(Ok(result)) => result,
            Ok(Err(_)) => Err(CaptureError::StartFailed(
                "Linux capture worker exited before startup completed".into(),
            )),
            Err(_) => Err(CaptureError::StartFailed(
                "Linux audio server did not open the default sink monitor in time".into(),
            )),
        };
        match startup {
            Ok(monitor_name) => {
                self.worker = Some(worker);
                self.frames = Some(frame_rx);
                self.monitor_name = Some(monitor_name);
                self.state = CaptureSourceState::Started;
                Ok(())
            }
            Err(error) => {
                // Dropping the worker also requests shutdown if start itself is cancelled.
                drop(worker);
                self.state = CaptureSourceState::Failed;
                Err(error)
            }
        }
    }

    async fn read_frame(&mut self) -> Result<AudioFrame, CaptureError> {
        let rx = self.frames.as_mut().ok_or(CaptureError::NotStarted)?;
        match timeout(FRAME_TIMEOUT, rx.recv()).await {
            Ok(Some(frame)) => Ok(frame),
            Ok(None) => {
                self.state = CaptureSourceState::Failed;
                self.frames.take();
                self.worker.take();
                Err(self
                    .worker_error
                    .lock()
                    .ok()
                    .and_then(|mut error| error.take())
                    .unwrap_or_else(|| {
                        CaptureError::ReadBufferFailed("Linux monitor stream ended".into())
                    }))
            }
            Err(_) => Err(CaptureError::ReadBufferFailed(
                "timed out waiting for Linux monitor audio".into(),
            )),
        }
    }

    async fn stop(&mut self) -> Result<(), CaptureError> {
        self.frames.take();
        self.monitor_name.take();
        let result = match self.worker.take() {
            Some(worker) => worker.close().await,
            None => Ok(()),
        };
        self.state = if result.is_ok() {
            CaptureSourceState::Stopped
        } else {
            CaptureSourceState::Failed
        };
        result
    }

    fn format(&self) -> AudioFormat {
        self.format
    }

    fn state(&self) -> CaptureSourceState {
        self.state
    }

    fn source_name(&self) -> &'static str {
        "linux_loopback"
    }

    fn device_name(&self) -> Option<String> {
        self.monitor_name.clone()
    }
}

struct Monitor {
    name: String,
    index: u32,
}

fn capture_monitor(
    format: AudioFormat,
    stop: &AtomicBool,
    frame_tx: &mpsc::Sender<AudioFrame>,
    startup: &mut Option<oneshot::Sender<Result<String, CaptureError>>>,
) -> Result<(), CaptureError> {
    let deadline = Instant::now() + START_TIMEOUT;
    let mut mainloop = Mainloop::new()
        .ok_or_else(|| CaptureError::AudioClientInitFailed("libpulse mainloop".into()))?;
    let mut context = Context::new(&mainloop, "LAN Audio")
        .ok_or_else(|| CaptureError::AudioClientInitFailed("libpulse context".into()))?;
    context
        .connect(None, context::FlagSet::NOAUTOSPAWN, None)
        .map_err(|error| {
            CaptureError::AudioClientInitFailed(format!(
                "connect to the current user's PulseAudio or PipeWire Pulse session: {error}"
            ))
        })?;

    wait_for(&mut mainloop, stop, deadline, || {
        match context.get_state() {
            context::State::Ready => Ok(true),
            context::State::Failed | context::State::Terminated => {
                Err(CaptureError::AudioClientInitFailed(format!(
                    "Linux audio session: {}",
                    context.errno()
                )))
            }
            _ => Ok(false),
        }
    })?;

    let monitor = find_default_monitor(&mut mainloop, &context, stop, deadline)?;

    let spec = sample::Spec {
        format: sample::Format::F32le,
        channels: format.channels as u8,
        rate: format.sample_rate_hz,
    };
    let mut stream = Stream::new(&mut context, "LAN Audio output monitor", &spec, None)
        .ok_or_else(|| CaptureError::CaptureClientInitFailed("libpulse recording stream".into()))?;
    let source_moved = Rc::new(Cell::new(false));
    let moved = Rc::clone(&source_moved);
    stream.set_moved_callback(Some(Box::new(move || moved.set(true))));
    let frame_bytes = (format.total_samples_per_frame() * SAMPLE_BYTES) as u32;
    // The audio server may round the requested fragment size; PCM framing below is independent.
    let attributes = BufferAttr {
        maxlength: frame_bytes * FRAME_QUEUE_LEN as u32,
        fragsize: frame_bytes,
        minreq: u32::MAX,
        prebuf: u32::MAX,
        tlength: u32::MAX,
    };
    stream
        .connect_record(
            Some(&monitor.name),
            Some(&attributes),
            stream::FlagSet::DONT_MOVE | stream::FlagSet::ADJUST_LATENCY,
        )
        .map_err(|error| {
            CaptureError::StartFailed(format!("open Linux output monitor: {error}"))
        })?;
    wait_for(&mut mainloop, stop, deadline, || match stream.get_state() {
        stream::State::Ready => Ok(true),
        stream::State::Failed | stream::State::Terminated => Err(CaptureError::StartFailed(
            "Linux default sink monitor could not be started".into(),
        )),
        _ => Ok(false),
    })?;
    if source_moved.get()
        || stream.get_device_index() != Some(monitor.index)
        || stream.get_device_name().as_deref() != Some(monitor.name.as_str())
    {
        return Err(CaptureError::StartFailed(
            "audio server did not select the verified default sink monitor".into(),
        ));
    }
    if stream.get_sample_spec().copied() != Some(spec) {
        return Err(CaptureError::UnsupportedMixFormat(
            "Linux output monitor did not provide 48 kHz stereo f32".into(),
        ));
    }
    if let Some(tx) = startup.take() {
        if tx.send(Ok(monitor.name)).is_err() {
            return Ok(());
        }
    }

    let mut framer = PcmFramer::new(format);
    while !stop.load(Ordering::Acquire) && !frame_tx.is_closed() {
        let events = iterate(&mut mainloop).map_err(CaptureError::ReadBufferFailed)?;
        // Fail closed if the server removes the pinned source or reports a
        // different source. Never read the default input or a substitute source.
        if source_moved.get()
            || stream.get_state() != stream::State::Ready
            || stream.get_device_index() != Some(monitor.index)
        {
            return Err(CaptureError::ReadBufferFailed(
                "Linux default sink monitor disconnected or changed; restart capture".into(),
            ));
        }
        if !drain_fragment(&mut stream, &mut framer, frame_tx)? && events == 0 {
            thread::park_timeout(EVENT_IDLE_WAIT);
        }
    }
    // Dropping the libpulse stream/context also cleans up all unsuccessful paths.
    Ok(())
}

fn find_default_monitor(
    mainloop: &mut Mainloop,
    context: &Context,
    stop: &AtomicBool,
    deadline: Instant,
) -> Result<Monitor, CaptureError> {
    let intro = context.introspect();
    let default_sink = Rc::new(RefCell::new(None));
    let value = Rc::clone(&default_sink);
    let operation = intro.get_server_info(move |info| {
        *value.borrow_mut() = info.default_sink_name.as_deref().map(str::to_owned);
    });
    wait_for_operation(mainloop, context, stop, deadline, operation)?;
    let sink = default_sink
        .borrow_mut()
        .take()
        .filter(|name| valid_device_name(name))
        .ok_or(CaptureError::DefaultDeviceNotFound)?;

    let monitor_info = Rc::new(RefCell::new(None));
    let value = Rc::clone(&monitor_info);
    let operation = intro.get_sink_info_by_name(&sink, move |result| {
        if let ListResult::Item(info) = result {
            if let Some(name) = info.monitor_source_name.as_deref() {
                *value.borrow_mut() = Some((name.to_owned(), info.monitor_source, info.index));
            }
        }
    });
    wait_for_operation(mainloop, context, stop, deadline, operation)?;
    let (name, index, sink_index) = monitor_info
        .borrow_mut()
        .take()
        .filter(|(name, index, _)| valid_device_name(name) && *index != pulse::def::INVALID_INDEX)
        .ok_or(CaptureError::DefaultDeviceNotFound)?;

    // A matching name is insufficient: the source must belong to this sink.
    let verified = Rc::new(RefCell::new(false));
    let value = Rc::clone(&verified);
    let expected_sink_index = sink_index;
    let operation = intro.get_source_info_by_index(index, move |result| {
        if let ListResult::Item(info) = result {
            *value.borrow_mut() = info.monitor_of_sink == Some(expected_sink_index);
        }
    });
    wait_for_operation(mainloop, context, stop, deadline, operation)?;
    if !*verified.borrow() {
        return Err(CaptureError::DefaultDeviceNotFound);
    }
    Ok(Monitor { name, index })
}

fn valid_device_name(name: &str) -> bool {
    !name.is_empty() && !name.starts_with('@') && !name.as_bytes().contains(&0)
}

fn wait_for_operation<F: ?Sized>(
    mainloop: &mut Mainloop,
    context: &Context,
    stop: &AtomicBool,
    deadline: Instant,
    mut operation: Operation<F>,
) -> Result<(), CaptureError> {
    let result = wait_for(mainloop, stop, deadline, || {
        if context.get_state() != context::State::Ready {
            return Err(CaptureError::DeviceActivationFailed(
                "Linux audio session ended while resolving the default monitor".into(),
            ));
        }
        match operation.get_state() {
            OperationState::Done => Ok(true),
            OperationState::Cancelled => Err(CaptureError::DeviceActivationFailed(
                "Linux default monitor lookup was cancelled".into(),
            )),
            OperationState::Running => Ok(false),
        }
    });
    if result.is_err() && operation.get_state() == OperationState::Running {
        operation.cancel();
    }
    result
}

fn wait_for(
    mainloop: &mut Mainloop,
    stop: &AtomicBool,
    deadline: Instant,
    mut ready: impl FnMut() -> Result<bool, CaptureError>,
) -> Result<(), CaptureError> {
    loop {
        if stop.load(Ordering::Acquire) || Instant::now() >= deadline {
            return Err(CaptureError::StartFailed(
                "Linux default monitor startup timed out or was cancelled".into(),
            ));
        }
        if ready()? {
            return Ok(());
        }
        if iterate(mainloop).map_err(CaptureError::StartFailed)? == 0 {
            thread::park_timeout(EVENT_IDLE_WAIT);
        }
    }
}

fn iterate(mainloop: &mut Mainloop) -> Result<u32, String> {
    match mainloop.iterate(false) {
        IterateResult::Success(events) => Ok(events),
        IterateResult::Quit(_) | IterateResult::Err(_) => Err("libpulse event loop ended".into()),
    }
}

fn drain_fragment(
    stream: &mut Stream,
    framer: &mut PcmFramer,
    frame_tx: &mpsc::Sender<AudioFrame>,
) -> Result<bool, CaptureError> {
    let read_failed = |error| CaptureError::ReadBufferFailed(format!("Linux monitor: {error}"));
    // Capture cannot await here; the bounded queue limits stale audio.
    // Preserve capture timestamps so later audio reflects any dropped frames.
    let mut emit = |frame| {
        let _ = frame_tx.try_send(frame);
    };
    match stream.peek().map_err(read_failed)? {
        PeekResult::Empty => return Ok(false),
        PeekResult::Hole(len) => framer.push_hole(len, &mut emit)?,
        PeekResult::Data(bytes) => framer.push(bytes, &mut emit)?,
    }
    stream.discard().map_err(read_failed)?;
    Ok(true)
}

struct PcmFramer {
    format: AudioFormat,
    pending: Vec<u8>,
    filled: usize,
    next_pts_ms: Option<u64>,
}

impl PcmFramer {
    fn new(format: AudioFormat) -> Self {
        Self {
            format,
            pending: vec![0; format.total_samples_per_frame() * SAMPLE_BYTES],
            filled: 0,
            next_pts_ms: None,
        }
    }

    fn push(
        &mut self,
        mut bytes: &[u8],
        emit: &mut impl FnMut(AudioFrame),
    ) -> Result<(), CaptureError> {
        while !bytes.is_empty() {
            let take = bytes.len().min(self.pending.len() - self.filled);
            self.pending[self.filled..self.filled + take].copy_from_slice(&bytes[..take]);
            self.advance(take, emit)?;
            bytes = &bytes[take..];
        }
        Ok(())
    }

    fn push_hole(
        &mut self,
        mut len: usize,
        emit: &mut impl FnMut(AudioFrame),
    ) -> Result<(), CaptureError> {
        while len > 0 {
            let take = len.min(self.pending.len() - self.filled);
            self.pending[self.filled..self.filled + take].fill(0);
            self.advance(take, emit)?;
            len -= take;
        }
        Ok(())
    }

    fn advance(
        &mut self,
        count: usize,
        emit: &mut impl FnMut(AudioFrame),
    ) -> Result<(), CaptureError> {
        self.filled += count;
        if self.filled != self.pending.len() {
            return Ok(());
        }
        let pts_ms = self.next_pts_ms.unwrap_or_else(now_ms);
        self.next_pts_ms = Some(pts_ms.saturating_add(u64::from(self.format.frame_duration_ms)));
        let samples: Vec<f32> = self
            .pending
            .chunks_exact(SAMPLE_BYTES)
            .map(|bytes| {
                let value = f32::from_le_bytes(bytes.try_into().expect("one complete f32 sample"));
                if value.is_finite() {
                    value.clamp(-1.0, 1.0)
                } else {
                    0.0
                }
            })
            .collect();
        let (peak, rms) = compute_peak_rms(&samples);
        let silence = peak == 0.0;
        emit(AudioFrame::new_with_meta(
            pts_ms,
            self.format,
            samples,
            silence,
            None,
            if silence {
                PacketKind::SilentPacket
            } else {
                PacketKind::AudioPacket
            },
            peak,
            rms,
        )?);
        self.filled = 0;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_expected_audio_shape_and_five_ms_frames() {
        let format = AudioFormat {
            frame_duration_ms: 5,
            ..AudioFormat::default()
        };
        let source = LinuxLoopbackCapture::new_default_output(format).unwrap();
        assert_eq!(source.format().total_samples_per_frame(), 480);
        assert!(matches!(
            LinuxLoopbackCapture::new_default_output(AudioFormat {
                channels: 1,
                ..format
            }),
            Err(CaptureError::UnsupportedMixFormat(_))
        ));
        assert!(matches!(
            LinuxLoopbackCapture::new_default_output(AudioFormat {
                frame_duration_ms: 0,
                ..format
            }),
            Err(CaptureError::UnsupportedMixFormat(_))
        ));
    }

    #[test]
    fn rejects_default_device_aliases_and_invalid_names() {
        assert!(valid_device_name("alsa_output.test.monitor"));
        assert!(!valid_device_name(""));
        assert!(!valid_device_name("@DEFAULT_SOURCE@"));
        assert!(!valid_device_name("monitor\0mic"));
    }

    #[test]
    fn frames_partial_fragments_and_holes_without_sample_loss() {
        let format = AudioFormat::default();
        let mut framer = PcmFramer::new(format);
        let mut frames = vec![];
        let pcm: Vec<u8> = [-0.25_f32, 0.5, f32::NAN, 2.0]
            .into_iter()
            .flat_map(f32::to_le_bytes)
            .collect();
        let mut emit = |frame| frames.push(frame);
        framer.push(&pcm[..9], &mut emit).unwrap();
        framer.push(&pcm[9..], &mut emit).unwrap();
        framer
            .push_hole(
                format.total_samples_per_frame() * SAMPLE_BYTES * 2 - pcm.len(),
                &mut emit,
            )
            .unwrap();
        assert_eq!(frames.len(), 2);
        assert_eq!(&frames[0].samples_f32[..4], &[-0.25, 0.5, 0.0, 1.0]);
        assert_eq!(frames[0].packet_kind, PacketKind::AudioPacket);
        assert!(frames[1].is_silence);
        assert_eq!(frames[1].packet_kind, PacketKind::SilentPacket);
        assert_eq!(frames[1].pts_ms - frames[0].pts_ms, 10);
    }

    #[tokio::test]
    async fn reads_before_start_fail_and_stop_is_idempotent() {
        let mut source = LinuxLoopbackCapture::new_default_output(AudioFormat::default()).unwrap();
        assert_eq!(source.read_frame().await, Err(CaptureError::NotStarted));
        source.stop().await.unwrap();
        source.stop().await.unwrap();
        assert_eq!(source.state(), CaptureSourceState::Stopped);
    }

    #[tokio::test]
    #[ignore = "requires an isolated PulseAudio/pipewire-pulse session with a default test sink"]
    async fn reads_pcm_from_the_test_sink_monitor() {
        assert!(
            std::env::var_os("PULSE_SERVER").is_some(),
            "point PULSE_SERVER at the isolated test instance"
        );
        let mut source = LinuxLoopbackCapture::new_default_output(AudioFormat::default()).unwrap();
        source.start().await.unwrap();
        assert_eq!(
            source.device_name().as_deref(),
            Some("lanaudio_test.monitor")
        );
        timeout(Duration::from_secs(5), async {
            loop {
                if source
                    .read_frame()
                    .await
                    .unwrap()
                    .samples_f32
                    .iter()
                    .any(|&sample| sample != 0.0)
                {
                    break;
                }
            }
        })
        .await
        .expect("play an audible test signal into lanaudio_test");
        source.stop().await.unwrap();
        assert_eq!(source.state(), CaptureSourceState::Stopped);
    }
}

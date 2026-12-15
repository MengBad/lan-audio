// Build on macOS: xcrun swiftc -O -parse-as-library -target arm64-apple-macos13.0 \
//   macos_system_audio.swift -o lan-audio-macos-capture (use x86_64 for Intel).
import CoreAudio
import CoreGraphics
import CoreMedia
import Darwin
import Foundation
import ScreenCaptureKit

private func status(_ value: String) {
    let line = value.replacingOccurrences(of: "\n", with: " ")
    try? FileHandle.standardError.write(contentsOf: Data("LAN_AUDIO_MACOS_V1 \(line)\n".utf8))
}

private func fail(_ message: String) -> Never {
    status("ERROR \(message)")
    Darwin.exit(1)
}

@available(macOS 13.0, *)
private final class Capture: NSObject, SCStreamOutput, SCStreamDelegate {
    let rate: Int
    let channels: Int

    init(rate: Int, channels: Int) {
        self.rate = rate
        self.channels = channels
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        fail("ScreenCaptureKit stopped: \(error.localizedDescription)")
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                of outputType: SCStreamOutputType) {
        guard outputType == .audio, sample.isValid, CMSampleBufferDataIsReady(sample),
              sample.numSamples > 0 else { return }

        guard let format = CMSampleBufferGetFormatDescription(sample),
              let desc = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              desc.mFormatID == kAudioFormatLinearPCM,
              desc.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              desc.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
              desc.mBitsPerChannel == 32, desc.mSampleRate == Double(rate),
              desc.mChannelsPerFrame == UInt32(channels) else {
            fail("ScreenCaptureKit returned an unsupported PCM format")
        }

        do {
            try sample.withAudioBufferList { buffers, _ in
                let frames = sample.numSamples
                let planar = desc.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
                let expectedBuffers = planar ? channels : 1
                let expectedChannels = planar ? 1 : channels
                guard buffers.count == expectedBuffers,
                      desc.mBytesPerFrame == UInt32(expectedChannels * MemoryLayout<UInt32>.size)
                else { fail("ScreenCaptureKit returned an unsupported PCM layout") }

                let data = buffers.map { buffer -> UnsafePointer<UInt32> in
                    guard buffer.mNumberChannels == UInt32(expectedChannels),
                          Int(buffer.mDataByteSize) >= frames * Int(desc.mBytesPerFrame),
                          let pointer = buffer.mData else {
                        fail("ScreenCaptureKit returned a truncated audio buffer")
                    }
                    return UnsafePointer(pointer.assumingMemoryBound(to: UInt32.self))
                }
                var output = [UInt32]()
                output.reserveCapacity(frames * channels)
                for frame in 0..<frames {
                    for channel in 0..<channels {
                        let value = planar ? data[channel][frame] : data[0][frame * channels + channel]
                        output.append(value.littleEndian)
                    }
                }
                try output.withUnsafeBytes { bytes in
                    try FileHandle.standardOutput.write(contentsOf: Data(bytes))
                }
            }
        } catch {
            fail("Could not deliver ScreenCaptureKit audio: \(error.localizedDescription)")
        }
    }
}

@main
struct MacosSystemAudio {
    @MainActor
    static func main() async {
        guard #available(macOS 13.0, *) else { fail("System audio capture needs macOS 13 or newer") }
        let args = CommandLine.arguments
        guard args.count == 3, let rate = Int(args[1]), [8000, 16000, 24000, 48000].contains(rate),
              let channels = Int(args[2]), (1...2).contains(channels) else {
            fail("Expected an audio sample rate (8000, 16000, 24000, 48000) and 1 or 2 channels")
        }

        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            fail("Allow Screen Recording (or Screen & System Audio Recording) in System Settings > Privacy & Security, then restart LAN Audio")
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: true
            )
            guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() })
                ?? content.displays.first else {
                fail("No display is available for ScreenCaptureKit system audio capture")
            }

            let output = Capture(rate: rate, channels: channels)
            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = false
            config.sampleRate = rate
            config.channelCount = channels

            let stream = SCStream(filter: filter, configuration: config, delegate: output)
            try stream.addStreamOutput(output, type: .audio,
                sampleHandlerQueue: DispatchQueue(label: "org.lan-audio.system-audio"))
            try await stream.startCapture()
            status("READY")
            // The Rust source owns the helper process and stops it by closing/killing it.
            // Keep the native stream and delegate alive until that happens.
            while !Task.isCancelled {
                try await Task.sleep(nanoseconds: 60_000_000_000)
            }
            withExtendedLifetime((stream, output)) {}
        } catch {
            fail("Cannot start system audio capture: \(error.localizedDescription)")
        }
    }
}

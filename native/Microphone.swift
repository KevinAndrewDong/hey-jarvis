import AVFoundation

final class Microphone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let samples = DispatchQueue(label: "local.heyjarvis.pcm")
    private let output = AVCaptureAudioDataOutput()
    private let input: FileHandle
    private let failed: () -> Void
    private var reported = false
    private var peak = 0
    private var lastMeter = 0.0
    var meter: ((Int) -> Void)?

    init(input: FileHandle, failed: @escaping () -> Void) {
        self.input = input
        self.failed = failed
    }

    func start() -> Bool {
        guard let mic = AVCaptureDevice.default(for: .audio),
              let device = try? AVCaptureDeviceInput(device: mic),
              session.canAddInput(device) else { return false }
        session.addInput(device)
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        output.setSampleBufferDelegate(self, queue: samples)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        session.startRunning()
        return session.isRunning
    }

    func stop() {
        session.stopRunning()
        try? input.close()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !reported else { return }
        guard let format = CMSampleBufferGetFormatDescription(sample),
              let pcm = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              pcm.mSampleRate == 16000, pcm.mBytesPerFrame == 2, pcm.mChannelsPerFrame == 1,
              let buffer = CMSampleBufferGetDataBuffer(sample) else {
            reported = true
            failed()
            return
        }
        let size = CMBlockBufferGetDataLength(buffer)
        guard size > 0 else { return }
        var data = Data(count: size)
        let status = data.withUnsafeMutableBytes {
            CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: size, destination: $0.baseAddress!)
        }
        do {
            if status != kCMBlockBufferNoErr { throw CocoaError(.fileReadUnknown) }
            try input.write(contentsOf: data)
            data.withUnsafeBytes { bytes in
                for sample in bytes.bindMemory(to: Int16.self) {
                    peak = max(peak, abs(Int(sample)))
                }
            }
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastMeter >= 0.35 {
                meter?(peak)
                peak = 0
                lastMeter = now
            }
        } catch {
            reported = true
            failed()
        }
    }
}

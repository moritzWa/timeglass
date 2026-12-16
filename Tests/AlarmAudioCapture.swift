// VM-only: record audio levels before the muted output device. The only
// sound-producing test app is Timeglass; the focus fixture is silent.
import AppKit
import ScreenCaptureKit
import CoreMedia
import AudioToolbox

final class AudioLevels: NSObject, SCStreamOutput, @unchecked Sendable {
    let file: FileHandle
    init(path: String) {
        FileManager.default.createFile(atPath: path, contents: nil)
        file = FileHandle(forWritingAtPath: path)!
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, let data = CMSampleBufferGetDataBuffer(sample) else { return }
        guard let format = CMSampleBufferGetFormatDescription(sample),
              let basic = CMAudioFormatDescriptionGetStreamBasicDescription(format),
              basic.pointee.mBitsPerChannel == 32,
              basic.pointee.mFormatFlags & kAudioFormatFlagIsFloat != 0 else { fatalError("Expected Float32 audio") }
        var length = 0
        var bytes: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(data, atOffset: 0, lengthAtOffsetOut: nil,
                                         totalLengthOut: &length, dataPointerOut: &bytes) == noErr,
              let bytes, length >= 4 else { return }
        let values = UnsafeRawPointer(bytes).assumingMemoryBound(to: Float.self)
        var peak: Float = 0, sum: Double = 0
        for i in 0..<(length / 4) {
            let value = values[i]
            if value.isFinite { peak = max(peak, abs(value)); sum += Double(value * value) }
        }
        let rms = sqrt(sum / Double(length / 4))
        let row = String(format: "%.6f,%.8f,%.8f,%d\n", ProcessInfo.processInfo.systemUptime, rms, peak, length / 4)
        file.write(Data(row.utf8))
    }
}

@main enum AlarmAudioCapture {
    static func main() async throws {
        precondition(ProcessInfo.processInfo.environment["TIMEGLASS_VM_TEST"] == "1", "VM only")
        let pid = pid_t(CommandLine.arguments[1])!
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first,
              let app = content.applications.first(where: { $0.processID == pid }) else { fatalError("QA app not found") }
        // System sound playback is not always attributed to the requesting app
        // by ScreenCaptureKit. Capture the otherwise silent VM mix instead.
        _ = app
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = 2; configuration.height = 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = false
        configuration.sampleRate = 48000; configuration.channelCount = 2
        let levels = AudioLevels(path: CommandLine.arguments[2])
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        try stream.addStreamOutput(levels, type: .audio, sampleHandlerQueue: DispatchQueue(label: "alarm.audio.qa"))
        try await stream.startCapture()
        try FileHandle.standardOutput.write(contentsOf: Data("READY: capturing app audio\n".utf8))
        try await Task.sleep(for: .seconds(Int(CommandLine.arguments[3])!))
        try await stream.stopCapture()
        try levels.file.close()
    }
}

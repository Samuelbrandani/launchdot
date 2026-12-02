import Foundation
@testable import LaunchdotCore

enum SyntheticFlutterOutput {
    static let pipeChunkBytes = 16 * 1024
    static let protocolLineInterval = 10

    static func chunks(totalLines: Int, chunkBytes: Int = pipeChunkBytes) -> [Data] {
        var text = String()
        text.reserveCapacity(totalLines * 96)
        for index in 0..<totalLines {
            text += line(at: index)
            text += "\n"
        }
        let bytes = Array(text.utf8)
        var chunks: [Data] = []
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + chunkBytes, bytes.count)
            chunks.append(Data(bytes[offset..<end]))
            offset = end
        }
        return chunks
    }

    static func line(at index: Int) -> String {
        if index % protocolLineInterval == 0 {
            return #"[{"event":"app.log","params":{"appId":"app-1","log":"flutter: structured line \#(index)","error":false}}]"#
        }
        return "flutter: plain log line \(index) with some typical payload to give it a realistic width"
    }
}

enum SyntheticMachineLines {
    static let corpus: [String] = [
        #"[{"event":"app.start","params":{"appId":"a1","deviceId":"d","directory":"/x","supportsRestart":true}}]"#,
        #"[{"event":"app.progress","params":{"appId":"a1","id":"1","progressId":null,"message":"Running Gradle task 'assembleDevDebug'...","finished":false}}]"#,
        #"[{"event":"app.started","params":{"appId":"a1"}}]"#,
        #"[{"event":"app.log","params":{"appId":"a1","log":"flutter: hello","error":true}}]"#,
        #"[{"event":"daemon.logMessage","params":{"level":"error","message":"Gradle build failed"}}]"#,
        #"[{"event":"app.stop","params":{"appId":"a1","error":"Device disconnected"}}]"#,
        #"[{"id":3,"result":{"code":0,"message":""}}]"#,
        #"[{"event":"daemon.connected","params":{"version":"0.6.1","pid":1}}]"#
    ]
}

struct IngestionPipeline {
    private var splitter = LineSplitter()
    private var history = RingBuffer<String>(capacity: PerfWorkload.historyCapacity)
    private(set) var totalLines = 0
    private(set) var protocolMessages = 0

    var retainedLines: Int { history.count }

    mutating func consume(_ chunk: Data) {
        for line in splitter.append(chunk) {
            handle(line)
        }
    }

    mutating func finish() {
        for line in splitter.flush() {
            handle(line)
        }
    }

    private mutating func handle(_ line: String) {
        totalLines += 1
        if MachineParser.parse(line) != nil {
            protocolMessages += 1
        }
        history.append(line)
    }
}

import Foundation

enum JSONRPCErrorCode: Int, Sendable {
    case parseError = -32700
    case invalidRequest = -32600
    case methodNotFound = -32601
    case invalidParams = -32602
    case internalError = -32603
}

enum JSONRPCID: Codable, Hashable, Sendable {
    case number(Int)
    case string(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Int.self) {
            self = .number(number)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        }
    }
}

struct JSONRPCEnvelope: Decodable {
    let id: JSONRPCID?
    let method: String?
}

struct JSONRPCRequest<Params: Decodable>: Decodable {
    let id: JSONRPCID?
    let method: String
    let params: Params?
}

struct JSONRPCErrorBody: Codable, Equatable {
    let code: Int
    let message: String
}

struct JSONRPCSuccess<Payload: Codable>: Codable {
    var jsonrpc: String
    let id: JSONRPCID
    let result: Payload

    init(id: JSONRPCID, result: Payload) {
        jsonrpc = "2.0"
        self.id = id
        self.result = result
    }
}

struct JSONRPCFailure: Codable {
    private enum CodingKeys: String, CodingKey {
        case jsonrpc, id, error
    }

    var jsonrpc: String
    let id: JSONRPCID?
    let error: JSONRPCErrorBody

    init(id: JSONRPCID?, code: JSONRPCErrorCode, message: String) {
        jsonrpc = "2.0"
        self.id = id
        error = JSONRPCErrorBody(code: code.rawValue, message: message)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        jsonrpc = try container.decode(String.self, forKey: .jsonrpc)
        id = try container.decodeIfPresent(JSONRPCID.self, forKey: .id)
        error = try container.decode(JSONRPCErrorBody.self, forKey: .error)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(jsonrpc, forKey: .jsonrpc)
        try container.encode(id, forKey: .id)
        try container.encode(error, forKey: .error)
    }
}

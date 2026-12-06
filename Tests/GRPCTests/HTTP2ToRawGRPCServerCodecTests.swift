/*
 * Copyright 2026, gRPC Authors All rights reserved.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
import EchoImplementation
import NIOCore
import NIOEmbedded
import NIOHPACK
import NIOHTTP2
import XCTest

@testable import GRPC

final class HTTP2ToRawGRPCServerCodecTests: GRPCTestCase {
  private func makeChannel() throws -> EmbeddedChannel {
    let provider = EchoProvider()
    let codec = HTTP2ToRawGRPCServerCodec(
      servicesByName: [provider.serviceName: provider],
      encoding: .disabled,
      errorDelegate: nil,
      normalizeHeaders: true,
      maximumReceiveMessageLength: .max,
      logger: self.logger
    )

    let channel = EmbeddedChannel(handler: codec)
    try channel.connect(to: SocketAddress(ipAddress: "127.0.0.1", port: 0)).wait()
    return channel
  }

  func testRequestTrailersResetTheStream() throws {
    let channel = try self.makeChannel()

    let requestHeaders: HPACKHeaders = [
      ":method": "POST",
      ":path": "/echo.Echo/Get",
      ":scheme": "http",
      "content-type": "application/grpc",
    ]
    let headers = HTTP2Frame.FramePayload.headers(.init(headers: requestHeaders))
    XCTAssertNoThrow(try channel.writeInbound(headers))
    XCTAssertTrue(channel.isActive)

    // HTTP/2 allows the client to send trailers but gRPC has no request trailers: the server must
    // reset the stream rather than crash.
    let trailers = HTTP2Frame.FramePayload.headers(.init(headers: ["foo": "bar"], endStream: true))
    XCTAssertNoThrow(try channel.writeInbound(trailers))

    let payload = try channel.readOutbound(as: HTTP2Frame.FramePayload.self)
    guard case let .some(.rstStream(errorCode)) = payload else {
      XCTFail("Expected RST_STREAM but got \(payload.debugDescription)")
      return
    }
    XCTAssertEqual(errorCode, .protocolError)

    channel.embeddedEventLoop.run()
    XCTAssertFalse(channel.isActive)
  }
}

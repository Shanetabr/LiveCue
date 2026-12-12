import CoreMIDI
import Foundation

/// MIDI 1.0 bytes shared by USB and Apple network MIDI, with real packet-list bounds.
enum MIDIWire {
    static func send(_ bytes: [UInt8], port: MIDIPortRef, destination: MIDIEndpointRef, time: MIDITimeStamp = 0) -> OSStatus {
        guard !bytes.isEmpty, bytes.count <= Int(UInt16.max), port != 0, destination != 0 else { return kMIDIInvalidClient }
        let size = max(MemoryLayout<MIDIPacketList>.size, bytes.count + 32)
        let storage = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<MIDIPacketList>.alignment)
        defer { storage.deallocate() }
        let list = storage.bindMemory(to: MIDIPacketList.self, capacity: 1)
        let first = MIDIPacketListInit(list)
        let added: UnsafeMutablePointer<MIDIPacket>? = MIDIPacketListAdd(list, size, first, time, bytes.count, bytes)
        guard added != nil else { return kMIDIMessageSendErr }
        return MIDISend(port, destination, list)
    }

    static func packets(_ list: UnsafePointer<MIDIPacketList>) -> [[UInt8]] {
        timedPackets(list).map(\.bytes)
    }

    struct Packet: Sendable {
        let time: MIDITimeStamp
        let bytes: [UInt8]
    }

    static func timedPackets(_ list: UnsafePointer<MIDIPacketList>) -> [Packet] {
        var result: [Packet] = []
        var packet = UnsafeRawPointer(list).advanced(by: MemoryLayout<MIDIPacketList>.offset(of: \.packet)!).assumingMemoryBound(to: MIDIPacket.self)
        for _ in 0..<list.pointee.numPackets {
            let data = UnsafeRawPointer(packet).advanced(by: MemoryLayout<MIDIPacket>.offset(of: \.data)!).assumingMemoryBound(to: UInt8.self)
            result.append(Packet(time: packet.pointee.timeStamp, bytes: Array(UnsafeBufferPointer(start: data, count: Int(packet.pointee.length)))))
            packet = UnsafePointer(MIDIPacketNext(packet))
        }
        return result
    }
}

import Foundation
import Testing
@testable import FogOfWorldKit

@Test func bitmapIsMSBFirst() throws {
    var data = Data(repeating: 0, count: FogBitmapBlock.byteCount)
    data[0] = 0x80
    let block = try FogBitmapBlock(bytes: data)
    #expect(block.contains(x: 0, y: 0))
    #expect(!block.contains(x: 1, y: 0))
}

@Test func syncArchiveRoundTripsOneBlock() async throws {
    var data = Data(repeating: 0, count: FogBitmapBlock.byteCount)
    data[0] = 0x80
    let bitmap = try FogBitmapBlock(bytes: data)
    let archive = try FogArchiveWriter.makeSyncArchive(blocks: [FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: bitmap)])
    let reader = try FogArchiveReader(data: archive)
    #expect(reader.summary == FogArchiveSummary(
        kind: .sync,
        bitmapEntryCount: 1,
        metadataEntryCount: 0,
        hierarchyEntryCount: 0,
        hashEntryCount: 0,
        otherEntryCount: 0
    ))
    let decoded = try await reader.decodeAllBlocks()
    #expect(decoded == [FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: bitmap)])
}

@Test func sparseHeaderPreservesBlockCoordinatesAndTileIdentity() async throws {
    var firstData = Data(repeating: 0, count: FogBitmapBlock.byteCount)
    firstData[0] = 0x80
    var secondData = Data(repeating: 0, count: FogBitmapBlock.byteCount)
    secondData[511] = 0x01
    let first = try FogBitmapBlock(bytes: firstData)
    let second = try FogBitmapBlock(bytes: secondData)
    let input = [
        FogBlock(tileID: 12_345, localX: 0, localY: 0, bitmap: first),
        FogBlock(tileID: 12_345, localX: 127, localY: 127, bitmap: second)
    ]
    let archive = try FogArchiveWriter.makeSyncArchive(blocks: input)
    let decoded = try await FogArchiveReader(data: archive).decodeAllBlocks()
    #expect(decoded == input)
}

@Test func rasterCoordinatesMatchFogWorldProjection() {
    #expect(FogRaster.worldCoordinate(longitude: 0, latitude: 0) == FogWorldCoordinate(x: 2_097_152, y: 2_097_152))
    #expect(FogRaster.worldCoordinate(longitude: 180, latitude: 0) == FogWorldCoordinate(x: 0, y: 2_097_152))
    let munich = FogRaster.worldCoordinate(longitude: 11.5755, latitude: 48.1374)
    #expect(munich == FogWorldCoordinate(x: 2_232_016, y: 1_455_604))
    #expect(FogRaster.blockAddress(for: munich).tileID == 177 * 512 + 272)
}

@Test func fwssArchiveIncludesBitmapHashMetadataAndHierarchy() async throws {
    var data = Data(repeating: 0, count: FogBitmapBlock.byteCount)
    data[0] = 0x80
    let bitmap = try FogBitmapBlock(bytes: data)
    let archive = try FogArchiveWriter.makeFWSSArchive(
        blocks: [FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: bitmap)]
    )
    let reader = try FogArchiveReader(data: archive)
    #expect(reader.summary.kind == .fwss)
    #expect(reader.summary.bitmapEntryCount == 1)
    #expect(reader.summary.hashEntryCount == 1)
    #expect(reader.summary.metadataEntryCount == 2)
    #expect(reader.summary.hierarchyEntryCount == 15)
    #expect(try await reader.decodeAllBlocks() == [FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: bitmap)])
}

@Test func zipPayloadChecksumIsValidated() async throws {
    let bitmap = FogBitmapBlock(repeating: 0x80)
    let archive = try FogArchiveWriter.makeSyncArchive(
        blocks: [FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: bitmap)]
    )
    var corrupt = archive
    let nameLength = Data("Sync/81dclhwjxd".utf8).count
    corrupt[30 + nameLength + 7] ^= 0x01
    do {
        _ = try await FogArchiveReader(data: corrupt).decodeAllBlocks()
        Issue.record("expected a ZIP checksum failure")
    } catch let error as FogError {
        #expect(error == .invalidChecksum)
    }
}


@Test func archiveHeaderCannotRaiseDecompressionBudget() async throws {
    var archive = try FogArchiveWriter.makeSyncArchive(
        blocks: [FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: FogBitmapBlock(repeating: 0x80))]
    )
    // Neither ZIP header can raise the decoder's budget.
    let central = zipCentralOffset(archive)
    archive[25] = 0x03
    archive[central + 27] = 0x03
    #expect(throws: FogError.outputTooLarge) { try FogArchiveReader(data: archive) }
}

@Test func archiveReadsFogTileWithAStreamingZIPDataDescriptor() async throws {
    let block = FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: FogBitmapBlock(repeating: 0x80))
    var archive = try FogArchiveWriter.makeSyncArchive(blocks: [block])
    let central = zipCentralOffset(archive)
    let descriptor = [0x50, 0x4b, 0x07, 0x08] + archive[14..<26]
    archive[6] |= 0x08
    archive[central + 8] |= 0x08
    archive.replaceSubrange(14..<26, with: repeatElement(UInt8(0), count: 12))
    archive.insert(contentsOf: descriptor, at: central)
    let newCentral = central + descriptor.count
    let offsetField = archive.count - 6
    for byte in 0..<4 {
        archive[offsetField + byte] = UInt8(truncatingIfNeeded: newCentral >> (byte * 8))
    }

    let reader = try FogArchiveReader(data: archive)
    #expect(try await reader.decodeAllBlocks() == [block])
}

@Test func archiveRejectsInvalidDirectoryAndLocalOffsets() throws {
    let block = FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: FogBitmapBlock(repeating: 0x80))
    let archive = try FogArchiveWriter.makeSyncArchive(blocks: [block])
    let central = zipCentralOffset(archive)
    #expect(throws: FogError.missingCentralDirectory) { try FogArchiveReader(data: archive.prefix(central)) }

    var corrupt = archive
    corrupt[central + 42] = 0x01
    #expect(throws: FogError.invalidEntry) { try FogArchiveReader(data: corrupt) }
}

@Test func archiveReadsZIP64EntryOffsetsAndRejectsAnOffsetOutsideTheFile() async throws {
    let block = FogBlock(tileID: 0, localX: 0, localY: 0, bitmap: FogBitmapBlock(repeating: 0x80))
    var archive = try FogArchiveWriter.makeSyncArchive(blocks: [block])
    let central = zipCentralOffset(archive)
    let directoryEnd = archive.count - 22
    let zip64Offset = Data([0x01, 0x00, 0x08, 0x00] + Array(repeating: 0, count: 8))
    archive[central + 30] = UInt8(zip64Offset.count)
    archive.replaceSubrange((central + 42)..<(central + 46), with: repeatElement(UInt8.max, count: 4))
    archive.insert(contentsOf: zip64Offset, at: directoryEnd)
    let directorySize = directoryEnd - central + zip64Offset.count
    let sizeField = archive.count - 10
    for byte in 0..<4 {
        archive[sizeField + byte] = UInt8(truncatingIfNeeded: directorySize >> (byte * 8))
    }
    #expect(try await FogArchiveReader(data: archive).decodeAllBlocks() == [block])

    // Int.max is representable but adding a local-header length to it would overflow.
    archive.replaceSubrange((directoryEnd + 4)..<(directoryEnd + 12),
                            with: [0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x7f])
    #expect(throws: FogError.invalidEntry) { try FogArchiveReader(data: archive) }
}

private func zipCentralOffset(_ archive: Data) -> Int {
    let field = archive.count - 6
    return (0..<4).reduce(0) { $0 | (Int(archive[field + $1]) << ($1 * 8)) }
}

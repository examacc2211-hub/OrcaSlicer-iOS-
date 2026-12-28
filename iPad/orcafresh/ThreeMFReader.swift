import Foundation
import simd

/// Reads the standard mesh/build subset of 3MF using the same concepts as OrcaSlicer's
/// 3MF model loader: package model XML, unit scaling, object meshes and build transforms.
/// Advanced Orca metadata, components, paint data and multi-material semantics are not yet imported.
enum ThreeMFReader {
    static func read(_ package: Data) throws -> STLMesh {
        let archive = try ZipReader(data: package)
        guard let modelEntry = archive.entries.first(where: { $0.name == "3D/3dmodel.model" }) else {
            throw ThreeMFError.invalidPackage
        }
        let xml = try archive.extract(modelEntry)
        let delegate = ThreeMFXMLDelegate()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        guard parser.parse(), !delegate.failed else {
            throw ThreeMFError.invalidModelXML
        }

        var triangles: [[SIMD3<Float>]] = []
        if delegate.buildItems.isEmpty {
            for object in delegate.objects.values {
                triangles.append(contentsOf: object.triangles.map { triangle in
                    triangle.map { object.vertices[$0] * delegate.unitScale }
                })
            }
        } else {
            for item in delegate.buildItems {
                guard let object = delegate.objects[item.objectID] else { continue }
                for triangle in object.triangles {
                    let points = triangle.map { object.vertices[$0] * delegate.unitScale }
                    triangles.append(points.map { apply(item.transform, to: $0) })
                }
            }
        }
        guard !triangles.isEmpty else { throw ThreeMFError.emptyMesh }
        return try STLMeshReader.makeMesh(triangles)
    }

    private static func apply(_ matrix: [Float], to p: SIMD3<Float>) -> SIMD3<Float> {
        guard matrix.count == 12 else { return p }
        // 3MF stores a 4x3 affine transform in column-major order.
        return SIMD3(
            matrix[0] * p.x + matrix[1] * p.y + matrix[2] * p.z + matrix[9],
            matrix[3] * p.x + matrix[4] * p.y + matrix[5] * p.z + matrix[10],
            matrix[6] * p.x + matrix[7] * p.y + matrix[8] * p.z + matrix[11]
        )
    }
}

private struct ThreeMFObject {
    let vertices: [SIMD3<Float>]
    let triangles: [[Int]]
}

private struct ThreeMFBuildItem {
    let objectID: String
    let transform: [Float]
}

private enum ThreeMFError: LocalizedError {
    case invalidPackage, invalidModelXML, emptyMesh
    var errorDescription: String? {
        switch self {
        case .invalidPackage: return "This 3MF package does not contain 3D/3dmodel.model."
        case .invalidModelXML: return "The 3MF model data could not be parsed."
        case .emptyMesh: return "The 3MF file contains no supported triangle mesh."
        }
    }
}

private final class ThreeMFXMLDelegate: NSObject, XMLParserDelegate {
    private(set) var objects: [String: ThreeMFObject] = [:]
    private(set) var buildItems: [ThreeMFBuildItem] = []
    private(set) var unitScale: Float = 1
    fileprivate var failed = false

    private var objectID: String?
    private var vertices: [SIMD3<Float>] = []
    private var triangles: [[Int]] = []

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes: [String: String] = [:]) {
        switch elementName {
        case "model":
            switch attributes["unit"] ?? "millimeter" {
            case "micron": unitScale = 0.001
            case "centimeter": unitScale = 10
            case "inch": unitScale = 25.4
            case "foot": unitScale = 304.8
            case "meter": unitScale = 1000
            default: unitScale = 1
            }
        case "object":
            objectID = attributes["id"]
            vertices = []
            triangles = []
        case "vertex":
            guard objectID != nil,
                  let x = Float(attributes["x"] ?? ""),
                  let y = Float(attributes["y"] ?? ""),
                  let z = Float(attributes["z"] ?? "") else { return }
            vertices.append(SIMD3(x, y, z))
        case "triangle":
            guard objectID != nil,
                  let a = Int(attributes["v1"] ?? ""),
                  let b = Int(attributes["v2"] ?? ""),
                  let c = Int(attributes["v3"] ?? ""),
                  a >= 0, b >= 0, c >= 0 else { return }
            triangles.append([a, b, c])
        case "item":
            guard let id = attributes["objectid"] else { return }
            let transform = (attributes["transform"] ?? "").split(whereSeparator: \.isWhitespace).compactMap { Float($0) }
            buildItems.append(ThreeMFBuildItem(
                objectID: id,
                transform: transform.count == 12 ? transform : [1,0,0, 0,1,0, 0,0,1, 0,0,0]
            ))
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        guard elementName == "object", let id = objectID else { return }
        if triangles.allSatisfy({ $0.allSatisfy { $0 < vertices.count } }) {
            objects[id] = ThreeMFObject(vertices: vertices, triangles: triangles)
        }
        objectID = nil
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) { failed = true }
}

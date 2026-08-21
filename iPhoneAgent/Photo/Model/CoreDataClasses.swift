// CoreDataClasses.swift
// 手写的 NSManagedObject 子类（与 PhotoManager.xcdatamodeld 对应）。
// 采用 manual 代码生成策略，避免 Xcode 自动代码生成在某些构建配置下不可见的问题。

import CoreData

// MARK: - PhotoAnalysis

@objc(PhotoAnalysis)
public class PhotoAnalysis: NSManagedObject {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<PhotoAnalysis> {
        return NSFetchRequest<PhotoAnalysis>(entityName: "PhotoAnalysis")
    }

    @NSManaged public var localIdentifier: String
    @NSManaged public var analysisVersion: Int32
    @NSManaged public var featurePrint: Data?
    @NSManaged public var faceEmbedding: Data?
    @NSManaged public var clipEmbedding: Data?
    @NSManaged public var perceptualHash: String?
    @NSManaged public var detectedFaceCount: Int32
    @NSManaged public var isAnalyzed: Bool
    @NSManaged public var analyzedAt: Date?
    @NSManaged public var duplicateGroupID: String?
    @NSManaged public var sceneLabelsCSV: String?

    @NSManaged public var faces: Set<FaceRecord>
    @NSManaged public var sceneTags: Set<SceneTag>
    @NSManaged public var duplicateGroup: DuplicateGroup?

    @objc(addFacesObject:)
    @NSManaged public func addToFaces(_ value: FaceRecord)
    @objc(removeFacesObject:)
    @NSManaged public func removeFromFaces(_ value: FaceRecord)

    @objc(addSceneTagsObject:)
    @NSManaged public func addToSceneTags(_ value: SceneTag)
    @objc(removeSceneTagsObject:)
    @NSManaged public func removeFromSceneTags(_ value: SceneTag)
}

// MARK: - FaceRecord

@objc(FaceRecord)
public class FaceRecord: NSManagedObject {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<FaceRecord> {
        return NSFetchRequest<FaceRecord>(entityName: "FaceRecord")
    }

    @NSManaged public var id: String
    @NSManaged public var localIdentifier: String?
    @NSManaged public var bboxX: Double
    @NSManaged public var bboxY: Double
    @NSManaged public var bboxW: Double
    @NSManaged public var bboxH: Double
    @NSManaged public var embedding: Data?
    @NSManaged public var personClusterID: String?

    @NSManaged public var photo: PhotoAnalysis?
    @NSManaged public var person: PersonCluster?
}

// MARK: - PersonCluster

@objc(PersonCluster)
public class PersonCluster: NSManagedObject {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<PersonCluster> {
        return NSFetchRequest<PersonCluster>(entityName: "PersonCluster")
    }

    @NSManaged public var clusterID: String
    @NSManaged public var displayName: String?
    @NSManaged public var representativeLocalIdentifier: String?
    @NSManaged public var isPinned: Bool
    @NSManaged public var createdAt: Date?
    @NSManaged public var updatedAt: Date?

    @NSManaged public var faces: Set<FaceRecord>

    @objc(addFacesObject:)
    @NSManaged public func addToFaces(_ value: FaceRecord)
    @objc(removeFacesObject:)
    @NSManaged public func removeFromFaces(_ value: FaceRecord)
}

// MARK: - SceneTag

@objc(SceneTag)
public class SceneTag: NSManagedObject {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<SceneTag> {
        return NSFetchRequest<SceneTag>(entityName: "SceneTag")
    }

    @NSManaged public var tagID: String
    @NSManaged public var label: String

    @NSManaged public var photos: Set<PhotoAnalysis>

    @objc(addPhotosObject:)
    @NSManaged public func addToPhotos(_ value: PhotoAnalysis)
    @objc(removePhotosObject:)
    @NSManaged public func removeFromPhotos(_ value: PhotoAnalysis)
}

// MARK: - DuplicateGroup

@objc(DuplicateGroup)
public class DuplicateGroup: NSManagedObject {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<DuplicateGroup> {
        return NSFetchRequest<DuplicateGroup>(entityName: "DuplicateGroup")
    }

    @NSManaged public var groupID: String
    @NSManaged public var suggestedKeepLocalIdentifier: String?

    @NSManaged public var members: Set<PhotoAnalysis>

    @objc(addMembersObject:)
    @NSManaged public func addToMembers(_ value: PhotoAnalysis)
    @objc(removeMembersObject:)
    @NSManaged public func removeFromMembers(_ value: PhotoAnalysis)
}

// MARK: - AnalysisProgress

@objc(AnalysisProgress)
public class AnalysisProgress: NSManagedObject {

    @nonobjc public class func fetchRequest() -> NSFetchRequest<AnalysisProgress> {
        return NSFetchRequest<AnalysisProgress>(entityName: "AnalysisProgress")
    }

    @NSManaged public var singletonID: String
    @NSManaged public var totalCount: Int32
    @NSManaged public var processedCount: Int32
    @NSManaged public var status: String?
    @NSManaged public var lastProcessedLocalIdentifier: String?
    @NSManaged public var startedAt: Date?
    @NSManaged public var updatedAt: Date?
    @NSManaged public var faceThresholdSnapshot: Double
}

// InfoMapBridge.h
// Objective-C bridging header exposing the InfoMap-based clustering C API to Swift.
// 用相对本文件所在目录的路径 include，不依赖 HEADER_SEARCH_PATHS：
// xcodebuild test 的 bridging header 依赖扫描不套用 app target 的搜索路径，裸文件名会报
// 'infomap_cluster.h' file not found。
#import "InfoMapLib/infomap_cluster.h"

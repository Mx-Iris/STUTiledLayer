# 把通用 C++ 基础代码抽成独立的 STUFoundation 库

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-08
- **最后更新**: 2026-12-09
- **项目类型**: library
- **所属愿景**: 无
- **关联提案**: [瓦片内局部重绘、分条并行绘制与预渲染调度](2026-12-07-rendering-performance.md)（最近一次大改 `STUTiledLayer.mm`，本提案不改它的逻辑）
- **实现分支 / PR**: STUTiledLayer `feature/stu-foundation`（合进 `main` 后删除）；STUFoundation 新仓库直接在 `main` 上
- **配套文档**: 无 —— STUFoundation 的 README 承担使用说明；维护者要知道的取舍在本提案与 STUFoundation 的 `CLAUDE.md` 里
- **网页版**: 同目录同名的 `.html`

## 摘要

新建公开仓库 `Mx-Iris/STUFoundation`，作为用户自己的 C++ 基础库，以 Swift Package Manager（SPM）包分发。第一批内容有两部分：一是 STUTiledLayer 里来自 STULabel 的通用 `stu` 层（`Vector`、`Optional`、`ArrayRef`、`FunctionRef`、`ArenaAllocator` 等 28 个头文件、5 个源文件）；二是 STULabel 里其余的通用件（`HashTable`、`ThreadLocalAllocator`、`SortedIntervalBuffer`、`IntervalSearchTable`、`AtomicEnum`、`Hash`）。代码原样搬，命名空间 `stu` 与宏前缀 `STU_` 不变，只做能编译、能独立成库所必需的最小改动。STUTiledLayer 改为依赖这个包，自己只保留与平台、图形相关的辅助代码。发布出去的 xcframework 仍然自带全部代码，使用方不需要额外依赖。

## 动机

- **基础代码被锁在一个项目里。** `STUTiledLayer/stu/` 里约 9000 行 C++ 基础设施（含内联存储的 `Vector`、不分配内存的 `FunctionRef`、`ArenaAllocator`、带边界检查的 `ArrayRef`）只服务 STUTiledLayer，用户的其他项目想用只能复制一份，两份副本各自修改、逐渐分叉。现状已经出现分叉：STUTiledLayer 里的 `Vector.hpp` 修过一处新版编译器下的移动赋值问题（见「前期调研」），用户 fork 的 STULabel 里还是旧写法。
- **通用代码和项目代码混在一个目录。** STULabel 原本把两层分开（`Internal/stu/` 是通用库，`Internal/*` 是 STULabel 自己的代码），STUTiledLayer 拆出来时压平进了同一个 `stu/` 目录，现在看不出哪些能复用、哪些只属于本项目。
- **STULabel 里还有没搬出来的通用件。** 哈希表、线程局部的 arena 分配器、区间查找表等同样与业务无关，但只存在于用户 fork 的 STULabel 里，用不上。

用户希望把这些代码收成自己的 C++ 基础库，供今后的项目直接依赖。

## 前期调研

- **现状代码怎么走的**
  - STUTiledLayer 的 `STUTiledLayer/stu/` 共 61 个文件，`namespace stu` 的通用层（来自 STULabel `Internal/stu/`）与 `namespace stu_label` 的项目层（`Rect`、`CoreGraphicsUtils`、`PurgeableImage`、`LayerVisibleBoundsObserver`、`CancellationFlag`、`Once`、`Unretained`、`Equal`、`InputClamping` 等）混放。
  - 通用层自成一体：它的 33 个文件（28 个头文件、`Allocation.cpp`、`ArenaAllocator.cpp`、`Assert.m`、`Optional.cpp`、`Vector.cpp`）没有一处引用项目层。项目层有 7 个文件按裸文件名引用通用层：`Common.hpp`、`LayerVisibleBoundsObserver.hpp`、`Once.hpp`、`PurgeableImage.hpp`、`Unretained.hpp`、`STUMainScreenProperties.m`、`STUObjCRuntimeWrappers-no-ARC.m`；`STUTiledLayer.mm` 已经写成 `"stu/Vector.hpp"`、`"stu/UniquePtr.hpp"`。
  - `DefineUIntOnCatalystToWorkAroundGlobalNamespacePollution.h` / `Undefine…` 是绕开 MacTypes.h 全局 `UInt` 的小头文件，`STUTiledLayer.mm`、`InputClamping.hpp`、`LayerVisibleBoundsObserver.hpp`、`PurgeableImage.mm` 按裸文件名引用它们；裸文件名能跨目录解析，靠的是 Xcode 的 header map，包里的头文件不在 header map 里。
  - `stu/module.modulemap` 为通用层定义 `stu`、`stu_config`、`stu_assert` 三个 Clang 模块，每个头文件一个子模块。
  - 目标设置：`CLANG_CXX_LANGUAGE_STANDARD = gnu++2b`，`MACH_O_TYPE = staticlib`，`WARNING_CFLAGS` 含 `-Wno-nullability-completeness`（`STUTiledLayer.xcodeproj/project.pbxproj:367-454`）。
- **STULabel 那边的情况**（用户 fork：`/Volumes/Repositories/Private/Fork/Library/STULabel`，`d6d1917`）
  - `STULabel/Internal/stu/` 35 个条目，比 STUTiledLayer 的通用层多一个 `stu_lldb_formatters.py`（lldb 里显示 `stu` 类型的格式化脚本）。
  - STUTiledLayer 的副本与 fork 的差异：引用路径从 `"stu/X.hpp"` 压平成 `"X.hpp"`；`Vector.hpp` 的移动赋值从 `static_cast<AllocatorRef&&>(*this) = std::move(other).allocator();` 改成了 `Base::allocator() = std::move(other).allocator();`；`InputClamping.hpp` 被裁剪（它属于项目层，不搬）。所以通用层以 STUTiledLayer 的副本为准。
  - 其余通用件都在 `namespace stu_label` 里，并且引用 `Common.hpp`；`Common.hpp` 除了把 `stu` 的类型引进 `stu_label`，还会引入 CoreFoundation、CoreGraphics、CoreText、Foundation、UIKit/AppKit 和 `STUMultiplePlatformAdapter.h`，且要求 ARC、禁止 `NDEBUG`：

    | 文件 | 行数 | 依赖 | Apple 类型 |
    |---|---|---|---|
    | `AtomicEnum.hpp` | 40 | `Common.hpp`、`<atomic>` | 无 |
    | `Hash.hpp` | 204 | `Common.hpp` | `CGPoint`、`CGSize`、`CGRect`、`NSObject`、`STUEdgeInsets` 的哈希重载 |
    | `HashTable.hpp` / `.mm` | 615 / 10 | `ThreadLocalAllocator.hpp`、`Hash.hpp`、两个 `UInt` 兼容头文件 | 无 |
    | `ThreadLocalAllocator.hpp` / `.mm` | 148 / 24 | `Common.hpp`、`stu/ArenaAllocator.hpp`、`<pthread.h>` | 无 |
    | `SortedIntervalBuffer.hpp` / `.mm` | 66 / 9 | `ThreadLocalAllocator.hpp` | `CGFloat` |
    | `IntervalSearchTable.hpp` / `.mm` | 51 / 17 | `Common.hpp`、`stu/BinarySearch.hpp`、两个 `UInt` 兼容头文件 | 无 |

    `STUEdgeInsets` 是 STULabel 的公开类型，不能带进基础库。这些文件用到的 `STU_` 宏只有 `STU_HAS_THREAD_LOCAL`，在 `ThreadLocalAllocator.hpp` 里自行定义。
  - 通用层里已经有 Objective-C 的部分（`NSFoundationSupport.hpp`、`Assert.m`），所以这个基础库本来就只面向 Apple 平台。
- **发版流程**：`.github/workflows/release.yml` 在 `macos-15` 上用 `latest-stable` 的 Xcode 打包，只检出本仓库；依赖公开仓库时不需要额外凭据。
- **许可**：BSD 2-Clause，要求保留原版权声明；STUTiledLayer 的 `NOTICE` 写明派生自 STULabel。
- **验证过什么**
  - **小实验：STUTiledLayer 的 Xcode 工程能否通过 SPM 引用 C++ 包，并编出自带全部代码的 xcframework** —— 做法：把通用层 33 个文件搬进本地包 `CXXInfrastructureSpike`（目标 `STUInfrastructure`，`publicHeadersPath: "include"`，头文件放 `include/stu/`，原有 module map 改路径后放在 `include/module.modulemap`），STUTiledLayer 目标链接这个包，项目层 7 个文件的引用加上 `stu/` 前缀；结论：可行。Xcode 把包预链接成一个 `STUInfrastructure.o`，放进静态框架每个架构的归档里，xcframework 不依赖这个包；包单独编译没有警告。证据：
    - `DEVELOPER_DIR=…Xcode-26.6.0… queued-build swift-xcode-build test --scheme STUTiledLayerTests` → 退出码 0，`tests: 35 passed, 0 failed`；iOS 模拟器版 `BUILD SUCCEEDED`。
    - 按 `Scripts/build-xcframework.sh` 的参数归档：iOS、iOS 模拟器、macOS、Mac Catalyst 用 Xcode 26.6 退出码 0；visionOS 两个版本在 Xcode 26.6 下报 `Unable to find a destination matching the provided destination specifier: { generic:1, platform:visionOS }`（本机 Xcode 26.6 没有 visionOS 目标，与本改动无关），改用 Xcode 27.2 退出码 0。每个架构 `ar -t` 都有 `STUInfrastructure.o`，`nm -gU` 能看到 `__ZN3stu6detail13throwBadAllocEv`。
    - 只链接 xcframework 的小程序：`clang -fobjc-arc -F …/macos-arm64_x86_64 -framework STUTiledLayer -framework QuartzCore -framework AppKit -lc++ main.m` → 退出码 0，运行输出 `drawing block calls: 7`。
    - 分支 `spike/shared-cpp-infrastructure-swiftpm`（本地，未推送）。
  - **小实验：基础库的测试能否用 Swift Testing 直接调用 C++ 模板** —— 做法：包里加一个 C++ 辅助目标定义 `using IntegerVector = stu::Vector<int>;`、`using OptionalInteger = stu::Optional<int>;`，Swift Testing 目标开启 `.interoperabilityMode(.Cxx)`；结论：不可行，改用 Objective-C++ 写的 XCTest。证据：
    - 第一次构建 `stu` 模块失败：`Ref.hpp:15:54: error: declaration of 'reference_wrapper' must be imported from module 'std.functional.reference_wrapper' before it is required`。`Ref.hpp` 用了 `std::reference_wrapper` 却没有 `#include <functional>`，补上后模块能编。
    - 之后 Swift 6.4.2 报 `cannot find 'IntegerVector' in scope`（`stu::Vector` 删除了复制构造，没有被导入），`OptionalInteger(5)` 报 `cannot convert value of type 'Int' to expected argument type 'stu.None'`（模板化的取值构造函数没有被导入）。
    - Objective-C++ XCTest 目标：`queued-build swift test` → 退出码 0，`Executed 2 tests, with 0 failures`。
    - 同一分支 `spike/shared-cpp-infrastructure-swiftpm`。

## 提议方案

1. **新建 STUFoundation 包**（本地路径 `/Volumes/Repositories/Private/Personal/Library/Multi/STUFoundation`，GitHub `Mx-Iris/STUFoundation`，公开）。一个库产品 `STUFoundation`，一个目标 `STUFoundation`；头文件放 `Sources/STUFoundation/include/stu/`，使用方照旧写 `#include "stu/Vector.hpp"`；Clang 模块名仍是 `stu`、`stu_config`、`stu_assert`。
2. **第一批内容**：
   - 通用层 33 个文件，以 STUTiledLayer 的副本为准原样搬入，外加两个 `UInt` 兼容头文件。代码改动只有三处，都以 `STUFoundation:` 注释标出：给 `Ref.hpp` 补上 `#include <functional>`，否则无法作为独立模块编译；`UniquePtr.hpp` 与 `RefCounting.hpp` 的可空性标注会让每个引用它们的文件收到 `-Wnullability-completeness` 警告，在这两个头文件内局部屏蔽；`BinarySearch.hpp` 补上 `#pragma once`。
   - STULabel 其余通用件 10 个文件与 `stu_lldb_formatters.py`。为了脱离 STULabel，只做五类最小改动：`stu_label` 改成 `stu`（命名空间与限定名）；`#import "Common.hpp"` 换成实际用到的 `stu` 头文件与系统头文件（`Hash.hpp`、`SortedIntervalBuffer.hpp` 需要 CoreGraphics）；删除 `Hash.hpp` 里 `STUEdgeInsets` 的哈希重载；`Hash.hpp` 的 `NSObject` 重载与 Foundation 引用放进 `#if __OBJC__`，让这个头文件在纯 C++ 里也能用；补上 `#pragma once`。每处改动都以 `STUFoundation:` 注释标出。
3. **测试**：Objective-C++ 写的 XCTest 目标 `STUFoundationTests`，覆盖有运行时行为的主要类型（`Vector`、`Array`、`Optional`、`ArrayRef`、`FunctionRef`、`ArenaAllocator`、`Range`、`UniquePtr`、`RC`、`ScopeGuard`、二分查找，以及 STULabel 的六个通用件），另有一个按纯 C++ 编译的文件证明这些头文件不依赖 Objective-C；类型工具与宏（`TypeTraits`、`Casts`、`Dollar` 等）只经这些测试间接编译（目前这些代码没有任何直接测试）。
4. **版本**：首个版本 `0.1.0`。STUTiledLayer 按「到下一个次版本为止」（`0.1.x`）依赖它，`0.x` 阶段的次版本可以带破坏性变更。
5. **STUTiledLayer 改为依赖 STUFoundation**：删掉 `STUTiledLayer/stu/` 里搬走的 36 个文件（通用层 33 个、module map、两个 `UInt` 兼容头文件），项目层的引用加 `stu/` 前缀，Xcode 工程加远程包依赖并提交 `Package.resolved`。项目层（`Rect`、`PurgeableImage` 等）留在原处。
6. **版权**：STUFoundation 的 `LICENSE` 与 `NOTICE` 沿用 STUTiledLayer 的写法，保留 Stephan Tolksdorf 的版权声明并注明派生自 STULabel。

### 非目标

- 不改成更新的 C++ 写法（`std::optional`、`std::span`、concepts 等），以后逐项另写提案。
- 不改命名空间 `stu`、宏前缀 `STU_`，不按用户的命名规范改搬入代码的标识符；在 STUFoundation 里新写的代码（测试、包清单）按用户的规范，不用缩写。
- 不搬几何与 Apple 桥接代码（`Rect`、`CoreGraphicsUtils`、`Equal`、`CancellationFlag`、`Once`、`Unretained`、`NSStringRef`、`NSArrayRef`、`DisplayScaleRounding`）和 STUTiledLayer 专用代码（`PurgeableImage`、`LayerVisibleBoundsObserver`、`InputClamping`）。
- 不提供 Swift 接口；小实验表明 Swift 的 C++ 互操作导入不了 `stu::Vector` 这类只能移动的类型。
- 不改用户 fork 的 STULabel。
- 不给 STUFoundation 配 GitHub Actions 持续集成，记为后续项。
- 不发布 STUTiledLayer 的新版本；下次发版时 Release 工作流会自动拉取 STUFoundation。

## 改动地图

STUFoundation 仓库（新建）：

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Package.swift` | 新增 | 产品与目标 `STUFoundation`、测试目标 `STUFoundationTests`；平台 iOS 13、macOS 10.15、Mac Catalyst 13、visionOS 1；`cxxLanguageStandard: .gnucxx20` | 以 SPM 包分发；平台下限与 STUTiledLayer 一致 | 1 |
| `Sources/STUFoundation/include/module.modulemap` | 移动 | 来自 `STUTiledLayer/stu/module.modulemap`，路径加 `stu/` 前缀；步骤 2 加入新头文件的子模块 | 保留原有的模块划分 | 1、2 |
| `Sources/STUFoundation/include/stu/*.hpp`、`Assert.h`、`Config.h`（28 个） | 移动 | 来自 `STUTiledLayer/stu/`，内容不变 | 通用层 | 1 |
| `Sources/STUFoundation/include/stu/Ref.hpp` | 修改 | 加 `#include <functional>` | 否则无法作为独立模块编译（小实验 2） | 1 |
| `Sources/STUFoundation/include/stu/UniquePtr.hpp`、`RefCounting.hpp` | 修改 | 文件内用 `#pragma clang diagnostic` 屏蔽 `-Wnullability-completeness` | 基础库没法替使用方在工程设置里关掉这个警告 | 1 |
| `Sources/STUFoundation/include/stu/BinarySearch.hpp` | 修改 | 加 `#pragma once` | 纯 C++ 文件引用两次会重复定义（第 2 轮自审） | 1 |
| `Sources/STUFoundation/include/stu/DefineUIntOnCatalystToWorkAroundGlobalNamespacePollution.h`、`Undefine…` | 移动 | 来自 `STUTiledLayer/stu/` | `HashTable`、`IntervalSearchTable` 需要；STUTiledLayer 改从包里引用 | 1 |
| `Sources/STUFoundation/stu/Allocation.cpp`、`ArenaAllocator.cpp`、`Assert.m`、`Optional.cpp`、`Vector.cpp` | 移动 | 来自 `STUTiledLayer/stu/`，内容不变 | 通用层的源文件 | 1 |
| `Sources/STUFoundation/include/stu/AtomicEnum.hpp`、`Hash.hpp`、`HashTable.hpp`、`ThreadLocalAllocator.hpp`、`SortedIntervalBuffer.hpp`、`IntervalSearchTable.hpp` | 新增 | 来自 STULabel fork 的 `Internal/`；`stu_label` 改 `stu`，`Common.hpp` 换成具体头文件，`Hash.hpp` 删 `STUEdgeInsets` 重载、`NSObject` 重载放进 `#if __OBJC__`，补 `#pragma once`；每处以 `STUFoundation:` 注释标出 | STULabel 其余通用件 | 2 |
| `Sources/STUFoundation/stu/HashTable.mm`、`ThreadLocalAllocator.mm`、`SortedIntervalBuffer.mm`、`IntervalSearchTable.mm` | 新增 | 同上 | 同上 | 2 |
| `Tools/stu_lldb_formatters.py` | 新增 | 来自 STULabel fork `Internal/stu/` | lldb 里显示 `stu` 类型；放在目标目录外，免得 SPM 报未处理文件 | 2 |
| `Tests/STUFoundationTests/*Tests.mm`、`PlainCPlusPlusUsage.cpp` / `.hpp` | 新增 | Objective-C++ XCTest，每个被测类型一组；一个按纯 C++ 编译的文件 | 搬入的代码目前没有直接测试 | 1、2 |
| `LICENSE`、`NOTICE`、`README.md`、`.gitignore`、`CLAUDE.md` | 新增 | 许可与派生说明、用法、给 agent 的构建与测试说明 | 公开仓库的基本文件 | 1 |

STUTiledLayer 仓库：

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `STUTiledLayer/stu/` 中通用层 33 个文件、`module.modulemap`、两个 `UInt` 兼容头文件 | 删除 | 已搬进 STUFoundation | 避免两份副本 | 4 |
| `STUTiledLayer/stu/Common.hpp`、`LayerVisibleBoundsObserver.hpp`、`Once.hpp`、`PurgeableImage.hpp`、`Unretained.hpp`、`STUMainScreenProperties.m`、`STUObjCRuntimeWrappers-no-ARC.m` | 修改 | 通用层引用加 `stu/` 前缀 | 头文件改由包提供 | 4 |
| `STUTiledLayer/STUTiledLayer.mm`、`stu/InputClamping.hpp`、`stu/LayerVisibleBoundsObserver.hpp`、`stu/PurgeableImage.mm` | 修改 | `UInt` 兼容头文件改成 `"stu/…"` | 包里的头文件不在 Xcode 的 header map 里 | 4 |
| `STUTiledLayer.xcodeproj/project.pbxproj` | 修改 | 加 `XCRemoteSwiftPackageReference`（`https://github.com/Mx-Iris/STUFoundation`，`upToNextMinorVersion` 从 `0.1.0`）与 `STUTiledLayer` 目标的产品依赖 | 改为依赖包 | 4 |
| `STUTiledLayer.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` | 新增 | 锁定 STUFoundation 版本 | 发版构建可复现 | 4 |
| `.gitignore` | 修改 | 原来整个忽略 `project.xcworkspace`，改为只放行其中的 `xcshareddata/swiftpm/Package.resolved` | 否则 `Package.resolved` 提交不进来 | 4 |
| `CLAUDE.md` | 修改 | 「Key support files」与「Language & build details」改成通用层来自 STUFoundation，`stu/` 只剩项目层 | 防止 agent 以为基础代码还在本仓库 | 4 |
| `README.md` | 修改 | 从源码构建需要拉取 STUFoundation | 使用方须知 | 4 |
| `docs/superpowers/specs/2026-12-08-stu-foundation.md` / `.html`、`docs/README.md` | 新增 / 修改 | 本提案与索引 | 文档 | 0 |

## 架构图

改了什么：

```text
Before                                         After
STUTiledLayer repo                             STUFoundation repo (public, SwiftPM)            +
└─ STUTiledLayer/stu/                          ├─ Sources/STUFoundation/include/
   ├─ generic layer (namespace stu)   ──move──▶│  ├─ module.modulemap  (stu, stu_config, stu_assert)
   │   28 headers, 5 sources, modulemap        │  └─ stu/  28 headers + Define/UndefineUInt…
   ├─ Define/UndefineUInt… headers    ──move──▶│          + AtomicEnum Hash HashTable ThreadLocalAllocator
   └─ project layer (namespace stu_label)      │            SortedIntervalBuffer IntervalSearchTable   (+ from STULabel)
       Rect CoreGraphicsUtils PurgeableImage   ├─ Sources/STUFoundation/stu/  .cpp .m .mm sources
       LayerVisibleBoundsObserver ...          ├─ Tests/STUFoundationTests/  Objective-C++ XCTest   +
                                               └─ Tools/stu_lldb_formatters.py                      +
STULabel fork (unchanged)
└─ Internal/HashTable ... ────────copy + namespace stu_label→stu─────────▲

                                               STUTiledLayer repo
                                               ├─ project.pbxproj: package STUFoundation 0.1.x     +
                                               └─ STUTiledLayer/stu/  project layer only            ~
```

构建与链接：

```text
xcodebuild archive -scheme STUTiledLayer
 ├─ resolve github.com/Mx-Iris/STUFoundation @ 0.1.x   (Package.resolved)
 ├─ compile STUFoundation sources ─▶ STUFoundation.o   (Xcode prelinks the package target)
 ├─ compile STUTiledLayer sources  (#include "stu/Vector.hpp" from the package include dir)
 └─ libtool -static ─▶ STUTiledLayer.framework/STUTiledLayer = { STUTiledLayer.o, ..., STUFoundation.o }

app ─links─▶ STUTiledLayer.xcframework only   (no STUFoundation dependency for consumers)
```

## 详细设计

### 包清单

```swift
// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "STUFoundation",
    platforms: [
        .iOS(.v13),
        .macOS(.v10_15),
        .macCatalyst(.v13),
        .visionOS(.v1),
    ],
    products: [
        .library(name: "STUFoundation", targets: ["STUFoundation"]),
    ],
    targets: [
        .target(
            name: "STUFoundation",
            path: "Sources/STUFoundation",
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("include/stu")],
            cxxSettings: [.headerSearchPath("include/stu")]
        ),
        .testTarget(
            name: "STUFoundationTests",
            dependencies: ["STUFoundation"]
        ),
    ],
    cxxLanguageStandard: .gnucxx20
)
```

- 头文件之间沿用 STUTiledLayer 副本里的同目录引用（`#include "Array.hpp"`），源文件靠 `headerSearchPath("include/stu")` 找到它们；使用方经 `publicHeadersPath` 写 `"stu/…"`。
- 不用 `unsafeFlags`：远程依赖的包不允许它。包的源文件本身没有警告；`UniquePtr.hpp`、`RefCounting.hpp` 被引用时会触发 `-Wnullability-completeness`，在这两个头文件里局部屏蔽。STUTiledLayer 目标保留自己的 `-Wno-nullability-completeness`，因为项目层的头文件仍需要。
- `.mm` 文件保持 `.mm`，原样搬。

### 模块映射

在原 module map 的 `module stu` 里，按原有写法给新头文件各加一个子模块：

```text
module stu {
  ...
  module AtomicEnum { header "stu/AtomicEnum.hpp" export * }
  module Hash { header "stu/Hash.hpp" export * }
  module HashTable { header "stu/HashTable.hpp" export * }
  module ThreadLocalAllocator { header "stu/ThreadLocalAllocator.hpp" export * }
  module SortedIntervalBuffer { header "stu/SortedIntervalBuffer.hpp" export * }
  module IntervalSearchTable { header "stu/IntervalSearchTable.hpp" export * }
}
```

两个 `UInt` 兼容头文件会被成对地包在别的头文件首尾，按 `textual header` 列入。

### STULabel 通用件的最小改动

以 `ThreadLocalAllocator.hpp` 为例：

```cpp
// Before (STULabel fork)
#import "Common.hpp"

#import "stu/ArenaAllocator.hpp"
...
#if !STU_HAS_THREAD_LOCAL
  #import <pthread.h>
#endif

namespace stu_label {

// After (STUFoundation)
// STUFoundation: added #pragma once; STULabel only included this header with #import.
#pragma once

// STUFoundation: moved from STULabel's namespace stu_label to stu, and included the stu headers
// directly instead of STULabel's Common.hpp.
#include "Utility.hpp"
#include "Vector.hpp"
#include "Parameter.hpp"

#import "stu/ArenaAllocator.hpp"
...
#if !STU_HAS_THREAD_LOCAL
  #import <pthread.h>
#endif

namespace stu {
```

`Hash.hpp` 删掉 `hashableBits(Sink, STUEdgeInsets)` 重载，保留 `CGPoint`、`CGSize`、`CGRect` 的重载并直接引入 `<CoreGraphics/CoreGraphics.h>`；`NSObject` 的重载和 `<Foundation/Foundation.h>` 放进 `#if __OBJC__`，只在 Objective-C++ 里提供，所以 `Hash.hpp` 与 `HashTable.hpp` 在纯 C++ 里也能用。没有 `#pragma once` 的头文件补上一行，因为 STULabel 只用 `#import` 引用它们，纯 C++ 文件用 `#include` 引用两次会重复定义。

### 测试

`Tests/STUFoundationTests/` 下每个被测类型一个 `.mm` 文件，`XCTestCase` 子类，直接用 C++ 调用；`PlainCPlusPlusUsage.cpp` 按纯 C++ 编译、在里面使用 `HashTable`，由 `HashTableTests` 调用：

```objc
#import <XCTest/XCTest.h>

#include "stu/Vector.hpp"

@interface VectorTests : XCTestCase
@end

@implementation VectorTests

- (void)testAppendingBeyondTheEmbeddedCapacityKeepsEveryElement {
  stu::Vector<int, 3> vector; // the inline capacity must be odd
  for (int value = 0; value < 10; ++value) {
    vector.append(value);
  }
  XCTAssertEqual(vector.count(), 10);
  XCTAssertEqual(vector[9], 9);
}

@end
```

### STUTiledLayer 的工程依赖

```text
XCRemoteSwiftPackageReference "STUFoundation"
  repositoryURL = "https://github.com/Mx-Iris/STUFoundation"
  requirement = { kind = upToNextMinorVersion; minimumVersion = 0.1.0; }
XCSwiftPackageProductDependency STUFoundation  → STUTiledLayer target packageProductDependencies + Frameworks phase
```

本地同时改两个库时，把 STUFoundation 的本地检出拖进 STUTiledLayer 工程，Xcode 会优先用同名的本地包。

### 已知限制

- STUTiledLayer 的 xcframework 里有一份 STUFoundation。App 若同时直接依赖 STUFoundation，版本相同时能正常链接；用 `-all_load` / `-force_load` 链接时两份都被载入，报重复符号。第 1 轮自审后用实验确认过：一个同时依赖 `STUFoundation 0.1.0` 与本地 xcframework 的可执行包，正常链接退出码 0、运行输出 `drawing block calls: 7, helper count: 100`；加 `-Xlinker -all_load` 后链接失败，报 `duplicate symbol '_stu_assertion_failed'`、`'stu::detail::throwBadAlloc()'`、`'stu::detail::throwBadOptionalAccess()'`、`'stu::BadOptionalAccess::what() const'`、`'stu::IntervalSearchTable::indexRange(stu::Range<float>) const'`。版本不同时内联模板来自两个版本，未经实验，按不支持处理。两个各自内嵌 STUFoundation 的二进制库同时出现在一个 App 里也属于这种情况。这些限制写进了 STUFoundation 的 README；需要时的办法（按版本加 inline namespace，或把这些符号设为隐藏）记为后续项。

## 替代方案考量

- **用 git subtree 把基础库源码拷进每个使用方**：发版流程完全不用改。否决：每个使用方各有一份副本，正是现在想消除的分叉；小实验已证明 SPM 包可行。
- **先在 STUTiledLayer 仓库里做本地包，以后再搬出去**：用户选择直接建独立公开仓库，让其他项目马上能用。
- **私有仓库**：要给 STUTiledLayer 的 Release 工作流配读取凭据。用户选择公开，BSD 许可允许。
- **搬时改成新写法、换用标准库**：用户选择原样搬，现代化另写提案，降低这一步的风险。
- **换成用户自己的命名空间与宏前缀**：每个使用方都要跟着改名，也不便与原作者的代码对比。用户选择保留 `stu`。
- **把几何与 Apple 桥接也做成第二个模块**：它们牵连 `STUMultiplePlatformAdapter.h` 等平台适配代码，要先拆依赖；用户这次没选。
- **用 Swift Testing 写测试**：小实验表明 Swift 导入不了 `stu::Vector` 和 `stu::Optional` 的取值构造函数，只能改用 Objective-C++ 的 XCTest。
- **通用件保留 `namespace stu_label`**：基础库里会同时有两个命名空间，`stu_label` 这个名字也只对 STULabel 有意义；用户选择以 `stu` 作为基础库的命名空间，所以统一改成 `stu`。

## 影响

### 源码兼容性（source compatibility）

纯内部改动。STUTiledLayer 的公开 Objective-C / Swift 接口不变，`stu` 头文件不在它的公开头文件里。对从源码构建 STUTiledLayer 的人：第一次构建要能访问 GitHub，拉取 STUFoundation。

### ABI 兼容性（条件项）

STUTiledLayer 以 `binaryTarget` 分发并开启 `BUILD_LIBRARY_FOR_DISTRIBUTION`。公开类与方法不变；内部 C++ 代码换了来源但内容不变，仍全部静态打进框架，使用方不需要新的依赖。xcframework 里多出一个 `STUFoundation.o` 归档成员，符号与原来相同。

### 下游影响

- 本仓库：`STUTiledLayer` 框架目标、`STUTiledLayerTests`、Example App（经框架间接使用，无需改动）。
- 下游仓库：FormMaster 通过 SPM 依赖 STUTiledLayer 的二进制版本，没有变化。用户 fork 的 STULabel 这次不改，以后可以改为依赖 STUFoundation。

### 文档与示例

STUFoundation 新写 README（来源、许可、内容清单、用法、测试方法）与 `CLAUDE.md`；STUTiledLayer 改 `CLAUDE.md` 的目录与构建说明、`README.md` 的从源码构建说明。

## API 演进与废弃策略

STUFoundation 是新库，从 `0.1.0` 起步，`0.x` 期间次版本可以带破坏性变更，STUTiledLayer 只接受补丁版本的自动升级。STUTiledLayer 没有被替代或废弃的 API，下次发版按补丁版本处理。

## 落地步骤

1. **建 STUFoundation 包，搬入通用层** —— 改动地图 STUFoundation 表第 1–7、11、12 行（测试只含通用层）
   - 依赖：无
   - 行为：`testAppendingBeyondTheEmbeddedCapacityKeepsEveryElement`；`testRemovingElementsShrinksTheCount`；`testOptionalWithoutValueIsFalse`；`testOptionalStoresAndReplacesItsValue`；`testArrayRefSlicesShareStorage`；`testFunctionRefCallsTheReferencedLambda`；`testArenaAllocatorKeepsEarlierAllocationsValidWhenItGrows`；`testArenaAllocatorAlignsEveryAllocation`；`testRangeContainsItsStartButNotItsEnd`；`testUniquePtrDestroysItsObjectOnce`；第 1 轮自审补上：`testArrayRepeatsAValueForItsCount`；`testZeroInitializedArrayStartsWithZeros`；`testReferenceCountedPointerDestroysItsObjectWhenTheLastReferenceGoes`；`testScopeGuardRunsItsHandlerOnScopeExit`；`testDismissedScopeGuardDoesNotRunItsHandler`；`testBinarySearchFindsTheFirstIndexWhereThePredicateHolds`；`testBinarySearchReturnsTheCountWhenThePredicateNeverHolds`
   - 验收：`queued-build swift test --scratch-path /Volumes/DerivedData/Agents.noindex/claude/SwiftPM/STUFoundation` → 退出码 0，上述测试全部通过，构建输出没有 `warning:`；再用 `xcodebuild build -scheme STUFoundation` 分别对 `generic/platform=iOS`、`iOS Simulator`、`macOS,variant=Mac Catalyst`、`visionOS` 构建 → 都是 `BUILD SUCCEEDED`
   - 证据（已完成）：`queued-build swift test --scratch-path /Volumes/DerivedData/Agents.noindex/claude/SwiftPM/STUFoundation` → 退出码 0，`Executed 10 tests, with 0 failures (0 unexpected)`，输出里没有 `warning:`。`queued-build xcodebuild build -scheme STUFoundation -destination <目标> -derivedDataPath …/DerivedData/STUFoundation CODE_SIGNING_ALLOWED=NO`（Xcode 27.2）四个目标都是退出码 0、`** BUILD SUCCEEDED **`、0 条警告。第一次跑测试时引用 `UniquePtr.hpp` 的测试文件出现 11 条 `-Wnullability-completeness` 警告，在头文件里局部屏蔽后消失（见决策日志）。STUFoundation 提交 `feat: add the generic stu layer from STUTiledLayer`（本地，第 3 步推送）
2. **搬入 STULabel 的其余通用件** —— STUFoundation 表第 2、8–11 行
   - 依赖：步骤 1
   - 行为：`testHashTableFindsInsertedKeys`；`testHashTableGrowsPastItsInitialCapacity`；`testThreadLocalAllocatorGivesEachThreadItsOwnArena`；`testTemporaryVectorAllocatesFromTheThreadArena`；`testSortedIntervalBufferMergesOverlappingIntervals`；`testSortedIntervalBufferDiscardsEmptyIntervals`；`testIntervalSearchTableFindsTheIntervalsOverlappingARange`；`testAtomicEnumStoresAndLoadsTheEnum`；`testEqualValuesHashEqually`；`testPositiveAndNegativeZeroHashEqually`；`testDifferentValuesHashDifferently`；第 1 轮自审补上：`testHashTableWorksFromPlainCPlusPlus`
   - 验收：同步骤 1 的命令 → 退出码 0，新旧测试全部通过、没有警告，四个平台都 `BUILD SUCCEEDED`；`grep -rn 'stu_label\|STUEdgeInsets\|Common.hpp' Sources` 没有输出
   - 证据（已完成）：`queued-build swift test --scratch-path …/SwiftPM/STUFoundation` → 退出码 0，`Executed 21 tests, with 0 failures (0 unexpected)`，日志里 `warning:` 为 0 条。四个目标的 `xcodebuild build` 都是退出码 0、`** BUILD SUCCEEDED **`、0 条警告。`grep` 只剩 5 行说明来源的注释（`AtomicEnum.hpp`、`Hash.hpp`、`ThreadLocalAllocator.hpp`、`IntervalSearchTable.hpp`、`SortedIntervalBuffer.hpp` 各一行），没有代码引用。第一次编译按报错补上了各文件真正用到的 `stu` 头文件（`IntervalSearchTable.hpp` 要 `ArrayRef.hpp`、`Range.hpp`，`Hash.hpp` 要 `Range.hpp`，`ThreadLocalAllocator.hpp` 要 `Vector.hpp`、`Parameter.hpp`）。STUFoundation 提交 `feat: add STULabel's generic hash table, arena and interval components`（本地）。第 1、2 轮自审之后（补了 8 个测试、每处改动的 `STUFoundation:` 注释与 7 个头文件的 `#pragma once`）重跑：`swift test` → 退出码 0，`Executed 29 tests, with 0 failures (0 unexpected)`，0 条警告，其中包括步骤 1 补上的 7 个测试与 `testHashTableWorksFromPlainCPlusPlus`；四个平台的 `xcodebuild build` 都是退出码 0、0 条警告。`PlainCPlusPlusUsage.cpp` 先加入对 7 个头文件的重复 `#include`，补 `#pragma once` 之前编译失败（`redefinition of 'AtomicEnum'`、`redefinition of 'ArrayBinarySearchResult'`、`redefinition of 'HashTableBucket_Key'` 等），之后通过
3. **发布 STUFoundation 0.1.0** —— 新建公开仓库并推送
   - 依赖：步骤 2
   - 行为：公开仓库 `Mx-Iris/STUFoundation` 存在，`main` 与标签 `0.1.0` 指向步骤 2 的提交
   - 验收：`gh repo view Mx-Iris/STUFoundation --json visibility` → `"PUBLIC"`；在一个空的临时目录里写一个依赖 `https://github.com/Mx-Iris/STUFoundation`（`from: "0.1.0"`）的包，`queued-build swift build` → 退出码 0（不带任何凭据拉取成功）
   - 证据（已完成）：`gh repo create Mx-Iris/STUFoundation --public --source . --push`，再推送附注标签 `0.1.0`（指向第 2 步的提交）。第 2 轮自审修复之后发布补丁版本 `0.1.1`（`5ed74a8`，只加 `#pragma once` 与注释），只改测试和文档的提交 `1af347c` 没有单独打版本号。`gh repo view Mx-Iris/STUFoundation --json visibility` → `PUBLIC`，默认分支 `main`。不登录访问 `https://github.com/Mx-Iris/STUFoundation` → HTTP 200；`GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0`（不读任何凭据配置）下 `git ls-remote … refs/tags/0.1.0` 能列出标签，同样环境里一个只依赖 `from: "0.1.0"`、用 `stu::Vector` 的临时包 `queued-build swift build` → 退出码 0，`Computed https://github.com/Mx-Iris/STUFoundation at 0.1.0`、`Build complete!`
4. **STUTiledLayer 改为依赖 STUFoundation** —— STUTiledLayer 表全部
   - 依赖：步骤 3
   - 行为：现有 35 个测试不变且全部通过（`STUTiledLayerTests`）；`STUTiledLayer/stu/` 只剩项目层
   - 验收：`DEVELOPER_DIR=/Applications/Xcode-26.6.0.app/Contents/Developer queued-build swift-xcode-build test --scheme STUTiledLayerTests …` → 退出码 0，`tests: 35 passed, 0 failed`；iOS 模拟器构建 `BUILD SUCCEEDED`；`git ls-files STUTiledLayer/stu | grep -E '/(Vector|Optional|ArrayRef|Allocation)\.'` 没有输出
   - 证据（已完成）：`DEVELOPER_DIR=/Applications/Xcode-26.6.0.app/Contents/Developer queued-build swift-xcode-build test --project STUTiledLayer.xcodeproj --scheme STUTiledLayerTests --derived-data-path …/DerivedData/STUTiledLayer-STUFoundation` → 退出码 0，`** TEST SUCCEEDED **`，`tests: 35 passed, 0 failed, 0 skipped`；同一 Xcode 的 iOS 模拟器构建 → 退出码 0，`** BUILD SUCCEEDED **`。`git ls-files` 检查没有输出（grep 退出码 1），`STUTiledLayer/stu/` 剩 25 个文件。删掉 36 个文件，改 10 个文件的引用。Xcode 解析出的 `Package.resolved` 先锁定 `0.1.0`（`86c1708d38074097d8ea303b7efff34b387fce9a`）。第 2 轮自审后改为 `0.1.1`（`5ed74a8157357d758e5948c0e25d58a80b95cb95`）：先清掉 agent 自己构建目录里的包缓存再解析，`STUFoundation: … @ 0.1.1`；重跑测试 → 退出码 0，`tests: 35 passed, 0 failed, 0 skipped`；iOS 模拟器构建 → `** BUILD SUCCEEDED **`

C1. **检查点：发布出去的 xcframework 仍然自带全部代码，发版环境能拉到依赖** —— 依赖：步骤 4
   - 验收：用一个全新的 `-clonedSourcePackagesDirPath` 临时目录运行 `xcodebuild -resolvePackageDependencies`，确认不靠本机缓存也能拉到 STUFoundation；按 `Scripts/build-xcframework.sh` 的参数、隔离的产物目录归档 6 个平台（visionOS 用 Xcode 27.2）→ 都成功，每个架构 `ar -t` 都有 STUFoundation 的预链接对象；只链接 xcframework 的小程序链接成功并运行；`Scripts/run-benchmark.sh … modes=automatic` 与改动前的 `main` 前后运行，「改一格」的重画面积相同、耗时在噪声范围内
   - 证据（已完成）：用 `-disablePackageRepositoryCache` 和一个空的 `-clonedSourcePackagesDirPath`、不读任何凭据配置运行 `xcodebuild -resolvePackageDependencies` → 退出码 0，`Fetching from https://github.com/Mx-Iris/STUFoundation`、`STUFoundation: … @ 0.1.0`。按 `Scripts/build-xcframework.sh` 的参数归档 6 个平台（iOS、iOS 模拟器、macOS、Mac Catalyst 用 Xcode 26.6，visionOS 两个用 Xcode 27.2）→ 都是退出码 0，`create-xcframework` 退出码 0；每个架构的归档里都有 1 个 `STUFoundation.o`，`nm -gU` 都能看到 `throwBadAlloc`。visionOS 两次归档有 6 条 `-Wunused-result` 警告，都在 `STUTiledLayer.mm:1285` 与 `:1558` 没改过的原子读取上，是 Xcode 27.2 的新检查，与本改动无关（后续项）。只链接新 xcframework 的小程序 → 链接退出码 0，运行输出 `drawing block calls: 7`。基准 `Scripts/run-benchmark.sh … modes=automatic`（Xcode 26.6）先在改动前的 `main` 上、紧接着在功能分支上运行，1 分钟负载 5.7 与 4.2：两次退出码 0；确定性指标完全相同（「改一格」重画 `1.0 cells`，三种速度的预渲染调用 10 / 36 / 110 次，同步绘制 0 屏）；耗时在噪声范围内，例如首帧轻内容 15.01 → 13.94 ms、重内容 38.00 → 36.04 ms，「改一格」轻内容 2.56 → 1.43 ms、重内容 1.43 → 1.67 ms。第 3 轮自审后在当前锁定的 `0.1.1` 上重做：全新、禁用缓存的 `-clonedSourcePackagesDirPath` 解析 → 退出码 0，`Fetching from https://github.com/Mx-Iris/STUFoundation`、`STUFoundation: … @ 0.1.1`；6 个平台用同一个全新目录归档（各自日志都是 `@ 0.1.1`）→ 都是退出码 0，每个架构 1 个 `STUFoundation.o` 并能看到 `throwBadAlloc`，警告与上次相同（只有 visionOS 的 6 条 `-Wunused-result`）；`create-xcframework` 退出码 0；只链接新 xcframework 的小程序链接退出码 0、运行输出 `drawing block calls: 7`。`0.1.0` 到 `0.1.1` 只多了 7 行 `#pragma once` 与注释，生成的代码不变，所以基准没有重跑

**收尾时必须判断两件事**（写进决策日志）：要不要配套文档（STUFoundation 的 README 是否足够）；有没有新术语要登记（项目没有术语表）。

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-08 | Created as Draft | 用户想把 STUTiledLayer 里来自 STULabel 的 C++ 代码收成自己的 C++ 基础库，供其他项目复用 |
| 2026-12-08 | 可选工序 | 用了带验收、做小实验，没用独立方案对比 |
| 2026-12-08 | 小实验结论 | SPM 包能被 STUTiledLayer 的 Xcode 工程引用，Xcode 把包预链接进静态框架，xcframework 仍然自带全部代码；Swift Testing 导入不了 `stu` 的模板，测试改用 Objective-C++ 的 XCTest；`Ref.hpp` 缺 `#include <functional>`，要补上才能作为独立模块编译 |
| 2026-12-08 | 澄清提问 | 用户选定：独立的公开仓库；除了通用层，再加 STULabel 的其余通用件；原样搬；保留命名空间 `stu` 与宏前缀 `STU_` |
| 2026-12-08 | 通用件改用 `stu` 命名空间 | 提问后查到 STULabel 的其余通用件都在 `stu_label` 里，并经 `Common.hpp` 依赖 UIKit/AppKit 与 STULabel 的平台适配代码，`Hash.hpp` 还引用 STULabel 的公开类型 `STUEdgeInsets`。原样搬会把这些依赖一起带进基础库，所以只做最小改动：命名空间改成 `stu`、`Common.hpp` 换成具体头文件、删掉 `STUEdgeInsets` 重载，其余代码不动 |
| 2026-12-08 | 名称、版本与位置 | 库名 `STUFoundation`，仓库 `Mx-Iris/STUFoundation`，本地放在 `Personal/Library/Multi/STUFoundation`；首版 `0.1.0`，STUTiledLayer 只接受 `0.1.x`；提案放在 STUTiledLayer 的 `docs/superpowers/specs/`，因为它也改 STUTiledLayer，而新库还不存在 |
| 2026-12-08 | Accepted | 用户批准，开始实现。在当前会话里实现，照提案跑验收并写证据 |
| 2026-12-08 | In Progress | STUTiledLayer 的功能分支 `feature/stu-foundation`（worktree `.worktrees/STUTiledLayer-STUFoundation`）记录提案与第 4 步；STUFoundation 新仓库直接在 `main` 上提交 |
| 2026-12-08 | 第 1 步：屏蔽两个头文件里的可空性警告 | `UniquePtr.hpp`、`RefCounting.hpp` 带有 `__nonnull` 标注，任何引用它们的文件都会因其余指针没有标注而收到 `-Wnullability-completeness` 警告。STULabel 与 STUTiledLayer 是在整个工程关掉这个警告；基础库没法替使用方关，`unsafeFlags` 又不能用于远程依赖，所以在这两个头文件内用 `#pragma clang diagnostic push/ignored/pop` 局部屏蔽，并加一行以 `STUFoundation:` 开头的注释说明原因。这是除 `Ref.hpp` 之外仅有的代码改动 |
| 2026-12-08 | 第 1 步：测试的调整 | `ArenaAllocator` 释放内存的时机从公开接口观察不到，把原定的一个测试改成两个可观察的行为：扩容后早先分配的内存仍然有效、每次分配都满足对齐。写测试时发现 `stu::Vector` 的内联容量必须是奇数（`static_assert(capacity > 0 && capacity%2 == 1)`），已写进 STUFoundation 的 README |
| 2026-12-08 | 第 2 步：`NSObject` 哈希重载只在 Objective-C++ 里提供 | `Hash.hpp` 原本经 `Common.hpp` 总是引入 Foundation，换成具体头文件后要么让每个使用者都变成 Objective-C++，要么把 `NSObject` 重载与 Foundation 引用放进 `#if __OBJC__`。选后者，`HashTable` 因此在纯 C++ 里也能用 |
| 2026-12-08 | 第 2 步：测试的调整 | 原定的 `testIntervalSearchTableFindsTheIntervalContainingAValue` 改为 `…FindsTheIntervalsOverlappingARange`，因为 `indexRange` 查的是与一个范围重叠的区间；另补了线程 arena 上的 `TempVector`、空区间被丢弃、`+0` 与 `-0` 哈希相同、不同值哈希不同四个测试 |
| 2026-12-08 | 第 4 步：放行 `Package.resolved` | 仓库的 `.gitignore` 原本忽略整个 `project.xcworkspace`，提案计划提交的 `Package.resolved` 因此进不了仓库。改成忽略工作区里的其余内容、只放行 `xcshareddata/swiftpm/Package.resolved`，而不是用 `git add -f` 强行加入，免得以后有人看不出这个文件为什么被跟踪 |
| 2026-12-08 | 第 1 轮自审 | 8 条发现（3 条一般、5 条建议），全部处理，没有拒绝的。STUFoundation 的 `CLAUDE.md` 与 README 原说代码「原样保留」、改动都有 `STUFoundation:` 注释，与 `stu_label` → `stu` 的改名不符：改写规则并在每个改过的 STULabel 文件里补上注释，`NOTICE` 同步。提案说「覆盖每个搬入的类型」言过其实：补上 `Array`、`RC`、`ScopeGuard`、二分查找的测试，并把说法改成覆盖有运行时行为的主要类型。已知限制漏了「App 直接依赖 STUFoundation、又链接自带它的 xcframework」：做链接实验确认版本相同时正常、`-all_load` 时重复符号，写进提案与 STUFoundation 的 README。另补一个按纯 C++ 编译的测试文件证明 `HashTable` 不需要 Objective-C，修正 STUTiledLayer `CLAUDE.md` 里 `-Wno-nullability-completeness` 的说明、步骤 2 证据里的注释行数和 README 的头文件清单，网页版按当前提案更新。STUFoundation 的这些修改只涉及测试、注释与文档，推送到 `main`，不另打版本号 |
| 2026-12-08 | 第 2 轮自审 | 先全量重审：7 条新发现（3 条一般、4 条建议）。复核第 1 轮：7 条已修好，R1-1 判为没修好，因为 `Ref.hpp` 新加的 `#include <functional>` 没有 `STUFoundation:` 注释，与「每处改动都有标注」的说法不符，现已补上。修了一个真实问题：STULabel 只用 `#import` 引用的 7 个头文件没有 `#pragma once`，纯 C++ 文件用 `#include` 引用两次会重复定义；先在 `PlainCPlusPlusUsage.cpp` 加入重复引用看到它编译失败，补 `#pragma once` 后通过，STUFoundation 因此发布 `0.1.1`，STUTiledLayer 改锁定 `0.1.1`。另外补上自审后 29 个测试的运行证据，改正详细设计里 `Hash.hpp`、`ThreadLocalAllocator.hpp` 的描述与示例、测试示例里非法的 `Vector<int, 4>`，文档索引的「Draft proposal」改为进行中。提案标题的 `Draft -` 前缀不改：本项目的提案在落地时才去掉这个前缀（见渲染性能提案），已记入已裁决清单 |
| 2026-12-08 | 第 3 轮自审 | 先全量重审：7 条新发现（2 条一般、5 条建议）。复核第 2 轮：6 条已修好，标题前缀的拒绝成立。处理：STUFoundation 的 README 与 `CLAUDE.md` 说通用层除 `STUFoundation:` 标注外与 STULabel 一致，漏了 STUTiledLayer 时期就有的两处差异（压平的引用路径、`Vector.hpp` 改写过的移动赋值），已改写说明；检查点 C1 的证据对应 `0.1.0`，已在 `0.1.1` 上重做解析、6 个平台归档与链接验证；两个线程 arena 测试断言偏弱，改为检查元素确实落在线程的初始缓冲区里、另一线程拿到的正是它自己的分配器；提案里「四类最小改动」「60 个文件」两处数字改正。`ThreadLocalAllocator.hpp` 不再经 `Common.hpp` 引入 `TargetConditionals.h` 这条判为误报：单独引用这个头文件、检查 `TARGET_OS_SIMULATOR` 是否定义的纯 C++ 文件能编译，现在的编译器会预先定义这些宏，且受影响的只有 32 位模拟器，本包支持的平台没有，已记入已裁决清单。STUFoundation 的这些修改只涉及测试与文档，推送到 `main`，不另打版本号 |
| 2026-12-08 | 自审收尾 | 共 3 轮，按规范到第 3 轮结束。第 1 轮 8 条、第 2 轮 7 条全部经后一轮复核为已解决（其中 1 条拒绝被认可）；没有未解决的发现；第 3 轮的 6 条修复（2 条一般、4 条建议）没有经过第 4 轮复审 |
| 2026-12-08 | 实现完成，待用户看过后收尾 | 步骤 1–4 与检查点 C1 完成。文档判断：STUFoundation 的 README 承担使用说明（内容、安装、用法、与内嵌它的二进制同时链接的限制），不另写使用指南；维护者要知道的取舍在本提案与 STUFoundation 的 `CLAUDE.md` 里，不另写实现说明；STUTiledLayer 的 `CLAUDE.md`、README、文档索引与已裁决清单已同步；项目没有术语表，也没有引入需要登记的新术语。后续项：STUFoundation 的持续集成；需要时用按版本的 inline namespace 或隐藏符号解决「同一 App 里有两份 STUFoundation」；`STUTiledLayer.mm:1285`、`:1558` 在 Xcode 27.2 下的 `-Wunused-result` 警告；把用户 fork 的 STULabel 改为依赖 STUFoundation |
| 2026-12-09 | Implemented | 用户确认收尾。步骤 1–4 与检查点 C1 完成，没有偏离方案之处。合并前 `main` 多了一个把框架部署目标提到 iOS 15、macOS 12 的提交，功能分支变基到它之后重跑验证：`DEVELOPER_DIR=/Applications/Xcode-26.6.0.app/Contents/Developer queued-build swift-xcode-build test --scheme STUTiledLayerTests …` → 退出码 0，`tests: 35 passed, 0 failed, 0 skipped`；同一 Xcode 的 iOS 模拟器构建 → 退出码 0，`** BUILD SUCCEEDED **`。项目的设计文档按日期命名、不编号，所以文件名不变，标题去掉 Draft 前缀。实验分支 `spike/shared-cpp-infrastructure-swiftpm` 在收尾时删除。文档判断：不另写使用指南或实现说明（理由见头部「配套文档」）；项目没有术语表，也没有引入需要登记的新术语。后续项不变：STUFoundation 的持续集成；需要时用按版本的 inline namespace 或隐藏符号解决「同一 App 里有两份 STUFoundation」；`STUTiledLayer.mm:1285`、`:1558` 在 Xcode 27.2 下的 `-Wunused-result` 警告；把用户 fork 的 STULabel 改为依赖 STUFoundation |

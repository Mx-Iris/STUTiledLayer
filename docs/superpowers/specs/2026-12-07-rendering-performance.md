# 瓦片内局部重绘、分条并行绘制与预渲染调度

- **状态**: Implemented
- **作者**: JH
- **创建日期**: 2026-12-07
- **最后更新**: 2026-12-08
- **项目类型**: library
- **所属愿景**: 无
- **关联提案**: [搬移内容时复用 tile 缓存](2026-09-21-cached-content-translation.md)（同样改动缓存复用路径）
- **实现分支 / PR**: `feature/rendering-performance`（已合进 `main`，分支已删除）
- **配套文档**: 无 —— 调用方契约已写进头文件与 README；维护者要知道的取舍在本提案的详细设计与决策日志里，预渲染调度的概要在 `CLAUDE.md`
- **网页版**: 同目录同名的 `.html`

## 摘要

把可重复运行的性能基准放进仓库，并做三项渲染优化：`setNeedsRedrawInRect:` 对屏幕上的瓦片只重画失效矩形，其余像素从旧位图复制；同步显示时把大瓦片切成几条横带并行绘制；预渲染改为最多几个后台任务同时进行，任务完成后自动续排，滚动停下后把当前方向的预渲染区域补完。公开 API 不变，只更新绘制回调与局部失效接口的文档约定。分条并行绘制经实测否决：文字绘制不随线程数扩展，切条只增加跨带重复绘制，首帧反而变慢。

## 动机

基准（见「前期调研」）在可视区 1600×1000 点、2 倍像素、表格式内容下测出三处短板：

1. **改一个格子要重画整块瓦片。** `TiledLayer::invalidateRect`（`STUTiledLayer/STUTiledLayer.mm:399`）把与矩形相交的瓦片整块清空，下次显示时整块交给绘制回调。自动模式的瓦片是 1600×405 点的横条，改一格平均重画约 295 格：轻内容 4.0 ms、重内容 14.7 ms（最大 25.6 ms），在 120 Hz 下每次编辑都可能掉帧。表格编辑正是宿主应用（FormMaster）最频繁的操作。
2. **小、中瓦片模式快速滚动时预渲染跟不上。** 预渲染每个方向同时只有一个任务，而且只在滚动触发的布局里才启动下一个（`STUTiledLayer.mm:303-331`），吞吐上限约为每帧一块瓦片。小瓦片模式每秒滚 5000 点时，13.1 屏内容退回主线程同步绘制；中瓦片模式、重内容、每秒 15000 点时，360 帧中有 81 帧超过 8.3 ms。
3. **首帧同步绘制的并行度受瓦片数量限制。** `display()` 按瓦片 `dispatch_apply`，自动模式下可视区只覆盖三块瓦片，重内容首帧 21.2 ms，只比单线程画一屏（31.8 ms）快 1.5 倍。

默认的自动模式在滚动时表现良好（最快每秒 15000 点也没有同步绘制，每帧主线程第 95 百分位低于 0.5 ms），本提案不改变它的瓦片尺寸与滚动行为。

## 前期调研

- **现状代码怎么走的**
  - 失效：`TiledLayer::invalidateRect`（`STUTiledLayer.mm:399-426`）把矩形换算成像素后四舍五入，对相交瓦片调用 `Tile::invalidate()`（`:1319`），后者取消任务、清空图层内容、丢弃 `PurgeableImage`。
  - 显示：`layout()` 遍历可见瓦片，没有图像的放进 `tempTileVector_`；`display()`（`:334`）对它们 `dispatch_apply` 调 `Tile::render`（`:1232`），每块瓦片新分配一个 `NSPurgeableData`，整块交给绘制回调，再 `setLayerImage`。
  - 预渲染：`prerenderTile1_`（纵向）与 `prerenderTile2_`（横向）各一个槽位；`layout()` 只在 `lastVisibleBoundsCenterDelta_` 非零、且该槽位空闲时启动一个任务（`:303-331`）；`display()` 等待落进可见区域的预渲染任务（`:362-380`）。
  - 位图：`PurgeableImage`（`stu/PurgeableImage.mm`）按页对齐分配 BGRA8、行宽取 32 字节整数倍，`createCGImage` 直接引用这块内存，不复制。
  - 复用路径：`moveContents`（`:428`）与 `resizeTiles`（`:1052`）把现有瓦片图像当作像素来源。
- **验证过什么**
  - **基准（基线）**：仓库外的探针 `Benchmark.swift`，用法与输出格式将原样进入步骤 1。机器为 M1 Max 10 核、macOS 27.2，运行时 1 分钟负载 4 到 8。数字为单次运行：

    | 自动模式 | 轻内容 | 重内容 |
    |---|---|---|
    | 单线程画一屏 | 6.7 ms | 31.8 ms |
    | 首帧（中位数） | 5.1 ms | 21.2 ms |
    | 滚动 1500 / 5000 / 15000 点每秒 | 同步绘制 0 屏，帧 p95 ≤ 0.5 ms | 同左 |
    | 改一格（中位数 / 最大） | 4.0 / 9.1 ms，约 295 格 | 14.7 / 25.6 ms，约 295 格 |

    | 小、中瓦片模式（快速滚动） | 结果 |
    |---|---|
    | 小，轻内容，5000 点每秒 | 13.1 屏同步绘制，预渲染 1.9 屏 |
    | 小，轻内容，15000 点每秒 | 45 屏同步绘制，预渲染 0 屏 |
    | 中，重内容，15000 点每秒 | 42.9 屏同步绘制，81 / 360 帧超过 8.3 ms |

    同一基准在所有图层销毁后内存回到约 10 MB，库没有泄漏。前两轮曾看到内存持续上涨，原因是没有 run loop 时隐式事务从不提交；基准已改为每帧调用 `CATransaction.flush()`。
  - **小实验：复制旧位图再只画失效矩形，是否明显快于整块重画** —— 做法：仓库外的 `SubtileRedrawSpike.swift` 模拟一块自动模式瓦片（3200×810 像素，约 10 MB），比较整块重画与「新分配缓冲区 + `memcpy` 旧位图 + 只画一格」，另测复用已缺页的缓冲区；结论：复制方案与内容复杂度无关，约 1.1 ms，其中约 1 ms 是新缓冲区首次触碰内存页的开销，复用缓冲区可降到约 0.27 ms；所以采用复制方案，不需要叠加小图层；证据：`./SubtileRedrawSpike` → `[light] full tile redraw 3.74 ms; copy + dirty redraw into a new buffer 1.11 ms, into a recycled buffer 0.26 ms`，`[heavy] full tile redraw 14.51 ms; ... new buffer 1.09 ms, recycled 0.27 ms`；实验不涉及仓库代码，未建分支，产物在 `/Volumes/DerivedData/Agents.noindex/claude/Probes/STUTiledLayer/SubtileRedrawSpike/`。
  - **小实验：把一屏内容切成横带多线程绘制，能否更快** —— 做法：仓库外的 `ParallelDrawingSpike.swift` 把 1600×1000 点、2 倍像素的一屏切成 1、3、10、20 条，各条画进独立的位图上下文，比较「每格 20 行文字」与「每格 20 个半透明椭圆」两种内容；结论：文字绘制不随线程数扩展（CoreText 的字形绘制在多线程下基本串行），图形内容能扩展，所以对以文字为主的表格内容，分条并行没有收益；证据：`./ParallelDrawingSpike` → `[text] 1 bands 37.57 ms, 3 bands 36.83 ms, 10 bands 36.92 ms, 20 bands 43.50 ms`，`[shapes] 1 bands 412.62 ms, 3 bands 256.27 ms, 10 bands 175.65 ms, 20 bands 249.76 ms`（运行时 1 分钟负载约 60，绝对值偏大，两种内容的对比仍然成立）；实验不涉及仓库代码，产物在 `/Volumes/DerivedData/Agents.noindex/claude/Probes/STUTiledLayer/ParallelDrawingSpike/`。
  - **Core Animation 的图像约束**：`CALayer.contents` 持有的 `CGImage` 是不可变的，直接改写它引用的内存属于未定义行为（Core Animation 可能已经复制或正在读取）。因此局部重绘必须写进新缓冲区，再替换图层内容。
  - **绘制回调的现有契约**：瓦片本来就在多个线程上并行绘制（`display()` 的 `dispatch_apply` 与后台预渲染），所以回调本就必须线程安全；传入的 `rect` 只是「要画的区域」，回调画到区域外的内容会被位图边界裁掉。分条和局部重绘只会让 `rect` 变小、调用次数变多，不引入新的线程要求。

## 提议方案

1. **基准进仓库。** 把探针整理成 `Benchmarks/TiledLayerBenchmark.swift`，配一个 `Scripts/run-benchmark.sh`：构建 Release 版框架、用 `swiftc -O` 编译基准并运行，构建产物目录由参数指定。帧与帧之间改为运行主 run loop，让步骤 4 的预渲染续排能在帧间推进。
2. **瓦片内局部重绘。** 瓦片新增「待重画区域」`dirtyFrame_`（像素坐标）。`invalidateRect` 把矩形向外取整到整像素；对**与可见区域相交、有图层且图层正显示图像、没有后台任务**的瓦片，只把相交部分并入 `dirtyFrame_`，旧图像继续显示；待重画区域达到瓦片面积一半时退回整块失效；其余瓦片照旧整块失效。`layout()` 把带待重画区域的可见瓦片放进显示列表；`display()` 用 `PurgeableImage::copyingPixels` 新分配缓冲区、复制旧像素，把上下文裁剪到待重画区域、清空后只对该区域调用绘制回调，再替换图层内容。维持一个不变量：**只有带图层的瓦片才可能有待重画区域**，瓦片失去图层时丢弃它的图像。`moveContents` 与 `resizeTiles` 不把带待重画区域的瓦片当作像素来源。
3. **分条并行绘制。** `display()` 里需要整块绘制的瓦片，在可见瓦片数少于可用核数时切成若干横带：先为整块瓦片分配缓冲区，再对「瓦片 × 横带」的工作项 `dispatch_apply`，每条横带在缓冲区的对应行区间上建上下文，只对该横带调用绘制回调。横带高度不小于 64 像素，工作项总数约为可用核数的两倍。后台预渲染不分条。
4. **预渲染调度。** 两个固定槽位改为最多 `prerenderTaskLimit()` 个（可用核数的一半，限制在 2 到 4 之间）。每次布局把空闲槽位填满：先纵向扇区，再横向扇区；`display()` 画完可见瓦片后也填一次，因为 `layout()` 在还有可见瓦片要同步绘制时会提前返回、不安排预渲染（快速滚动时几乎每帧如此）。记住最后一次非零的滚动方向 `prerenderDirection_`，滚动停下后仍按这个方向把当前扇区补完。任务完成时经主队列回调 `-[STUTiledLayer stu_prerenderTaskDidFinish]`，仍有未完成扇区时请求一次布局，用来续排下一个任务。内容失效（`setNeedsRedraw`、`setNeedsRedrawInRect:`、`moveContents`）、内存回收与瓦片重排时清空记住的方向，预渲染等下一次滚动再恢复，与旧行为一致。`display()` 按启动顺序等待落进可见区域的所有预渲染任务。

### 非目标

- 不增删公开 API，不改瓦片尺寸算法与默认的自动模式。
- 不做缓冲区复用池（实验显示能把局部重绘从约 1.1 ms 再降到约 0.27 ms，留作后续提案，需要先定池大小与内存压力策略）。
- 不改用 IOSurface 或 GPU 绘制，不优化 Core Animation 提交与上传（基准测不到这一段）。
- 不对后台预渲染做分条，也不在应用进入后台后预渲染（保留 `applicationDidEnterBackground` 的现有行为）。
- 不改 iOS、visionOS 特有代码；共享代码的改动在 iOS 模拟器上编译验证。

## 改动地图

| 文件 / 类型 | 动作 | 改什么 | 为什么 | 步骤 |
|---|---|---|---|---|
| `Benchmarks/TiledLayerBenchmark.swift` | 新增 | 由探针整理而来的基准：两种负载规模、四种瓦片模式、首帧 / 滚动 / 改一格三项；帧间运行主 run loop、每帧 `CATransaction.flush()`；每次首帧前等待 0.5 秒，避开上一个图层的后台预渲染 | 优化前后可重复对比 | 1, 4 |
| `Scripts/run-benchmark.sh` | 新增 | 参数为产物目录；构建 Release 框架、编译并运行基准；尊重 `DEVELOPER_DIR` | 一条命令复现 | 1 |
| `CLAUDE.md` | 修改 | 基准用法；Architecture 中预渲染描述改为多任务与续排 | 指令与代码一致 | 1, 4 |
| `docs/README.md` | 修改 | 登记本提案 | 文档索引 | 1 |
| `STUTiledLayer/stu/PurgeableImage.hpp` / `.mm` · `PurgeableImage` | 修改 | 新增静态工厂 `copyingPixels(const PurgeableImage&, FunctionRef<void(CGContext*)>)`（步骤 3 计划的分配构造与 `drawRows` 随该步否决，未落地） | 局部重绘要直接操作缓冲区 | 2 |
| `STUTiledLayer/STUTiledLayer.mm` · `TiledLayer::Tile` | 修改 | 新增 `dirtyFrame_` 及 `hasDirtyFrame` / `canRedrawPartially` / `tryAddDirtyFrame`、`renderDirtyFrame`（步骤 3 计划的 `renderRows` 未落地）；`invalidate()` 清空待重画区域；`startPrerenderTask` 增加完成回调参数 | 瓦片级的新渲染方式 | 2, 3, 4 |
| `STUTiledLayer/STUTiledLayer.mm` · `TiledLayer::invalidateRect` | 修改 | 向外取整；按上文规则记录待重画区域或整块失效 | 局部重绘入口 | 2 |
| `STUTiledLayer/STUTiledLayer.mm` · `TiledLayer::layout` / `display` | 修改 | 带待重画区域的可见瓦片进入显示列表，不再可见的整块失效；`display()` 按瓦片并行执行局部或整块绘制，结束后替换或设置图层内容，再安排预渲染 | 局部重绘与预渲染 | 2, 4 |
| `STUTiledLayer/STUTiledLayer.mm` · `removeTileLayer` / `moveContents` / `resizeTiles` | 修改 | 维持「只有带图层的瓦片才有待重画区域」；带待重画区域的瓦片不作像素来源 | 避免复用过期像素 | 2 |
| `STUTiledLayer/STUTiledLayer.mm` · `TiledLayer` 预渲染成员 | 修改 | `prerenderTile1_` / `prerenderTile2_` 及时间戳换成 `PrerenderSlot prerenderSlots_[4]`、`prerenderDirection_`；新增静态函数 `prerenderTaskLimit()`、`schedulePrerenderTasks`、`nextTileToPrerender`、`awaitVisiblePrerenderTasks`、`prerenderTaskDidFinish`；失效、内存回收与重排瓦片时清空 `prerenderDirection_`；`clearPrerenderTilePointer`、`abandonTileIfUsedByTaskElseMakeItPurgeableOrDeleteIt`、`isTileUsedByTask` 改为按槽位查找 | 多任务与续排 | 4 |
| `STUTiledLayer/STUTiledLayer.mm` · `STUTiledLayer` | 修改 | 私有方法 `-stu_prerenderTaskDidFinish`，转发给 `impl.prerenderTaskDidFinish()` | 主线程续排入口 | 4 |
| `STUTiledLayer/STUTiledLayer.h` | 修改 | `drawingBlock` 与 `setNeedsRedrawInRect:` 的文档注释：`rect` 可能是瓦片的一部分、上下文已裁剪到它、会被多个线程同时调用；失效矩形向外取整，应覆盖所有外观改变的像素 | 调用方契约 | 2 |
| `README.md` | 修改 | Usage 中补充绘制回调契约与局部重绘行为 | 公开文档 | 2 |
| `Tests/Support/TiledLayerTestSupport.swift` | 新增 | 从 `ContentTranslationTests.swift` 抽出 `DrawingRecorder`、`makeLayer`、`renderedPixels`、`patternedImage`、`movedImage`、`drawUprightImage` | 新测试复用 | 2 |
| `Tests/ContentTranslationTests.swift` | 修改 | 删除被抽出的 helper，改用共用版本 | 去重 | 2 |
| `Tests/PartialRedrawTests.swift` | 新增 | 局部重绘的像素与面积测试 | 回归保护 | 2 |
| `Tests/PrerenderSchedulingTests.swift` | 新增 | 并发预渲染与停下后续排 | 回归保护 | 4 |
| `docs/superpowers/specs/2026-12-07-rendering-performance.md` / `.html` | 新增 | 本提案与网页版 | 决策记录 | 1 |

## 架构图

失效与显示路径：

```text
-[STUTiledLayer setNeedsRedrawInRect:]
  TiledLayer::invalidateRect(rect)
-   round rect to nearest pixels
+   round rect outward to whole pixels
    for tile in affected tiles:
-     tile.invalidate()                              // drop the whole image
+     if tile.hasLayer && tile.layerHasImage && !tile.task && tile.frame overlaps visibleBounds_:
+       if tile.tryAddDirtyFrame(rect ∩ tile.frame): continue   // old pixels stay on screen
+     tile.invalidate()                                            // also when half the tile is stale

TiledLayer::layout()                                 // visible tiles
-   skip tile if layerHasImage
+   skip tile if layerHasImage && !hasDirtyFrame
+   tile with dirtyFrame -> displayTiles

TiledLayer::display()
-   dispatch_apply(displayTiles)  -> Tile::render(whole frame)
+   build work items:
+     dirty tile       -> Tile::renderDirtyFrame     // PurgeableImage::copyingPixels + clip + draw dirty rect
+     tile to draw     -> PurgeableImage(size) once, then Tile::renderRows(band) per row band
+   dispatch_apply(work items)
-   setLayerImage
+   dirty tile: clear dirtyFrame and layer contents, then setLayerImage
```

预渲染调度：

```text
TiledLayer::layout()
-   if d.y != 0 && slot1 idle: start one task (vertical sector)
-   if d.x != 0 && slot2 idle: start one task (horizontal sector)
+   if centerDelta != 0: prerenderDirection_ = sign(centerDelta)
+   schedulePrerenderTasks()        // only when no visible tile still needs drawing

TiledLayer::display()
+   ... after drawing visible tiles:
+   schedulePrerenderTasks()        // the case layout() skips
+     while idle slots (up to prerenderTaskLimit()):
+       tile = next tile in vertical sector, else in horizontal sector
+       start task(tile, completion)

Tile::startPrerenderTask(..., completion)
    background queue: render -> status exchange
+   completion -> main queue -> -[STUTiledLayer stu_prerenderTaskDidFinish]
+                            -> TiledLayer::prerenderTaskDidFinish()
+                            -> setNeedsLayout() if a sector is unfinished

TiledLayer::display()
-   await prerenderTile1_ / prerenderTile2_ if visible
+   awaitVisiblePrerenderTasks()    // every visible slot, in start order
```

## 详细设计

### PurgeableImage 新增接口

```cpp
// PurgeableImage.hpp
class PurgeableImage {
public:
  /// Allocates an image without drawing into it. The pixels start transparent (zero-filled).
  /// The data stays non-purgeable until the first CGImage is created.
  PurgeableImage(SizeInPixels<UInt32>, STUPredefinedCGImageFormat, STUCGImageFormatOptions);

  /// Draws into the given pixel rows (counted from the top) of an image created by the
  /// allocating constructor. The context covers only those rows, with an identity CTM over them.
  /// Safe to call concurrently for disjoint row ranges before the first CGImage is created.
  void drawRows(Range<UInt32> rows, FunctionRef<void(CGContext*)> drawingFunction);

  /// Returns a new image with the size and format of `source`, whose pixels start as a copy of
  /// `source`, then runs `drawingFunction`. Returns an empty image if `source` was purged.
  /// The caller keeps `source` alive and non-purgeable for the duration of the call.
  static PurgeableImage copyingPixels(const PurgeableImage& source,
                                      FunctionRef<void(CGContext*)> drawingFunction);
};
```

`copyingPixels` 读取 `source.data_.bytes`：屏幕上的瓦片其图像正被图层内容引用，对应的 `CGImage` 已经调用过 `beginContentAccess`，数据不会被清除；函数仍检查 `data_` 非空并在失败时返回空图像，调用方退回整块重画。

### 局部重绘

- `Tile::dirtyFrame_`：`Rect<SInt>`，层像素坐标，空矩形表示没有待重画区域。`invalidateRect` 只对与 `visibleBounds_` 相交的瓦片做局部重绘（`visibleBounds_` 不会像 `visibleTileRect_` 那样被同一帧里更早的失效重置）；可视区外仍保留图层的瓦片照旧整块失效、清空图层内容。`canRedrawPartially()` 判断瓦片有图层、图层正显示图像且没有任务；`tryAddDirtyFrame` 把新区域与 `frame_` 求交，与重叠或相邻的已有区域合并成包住它们的矩形，互不相邻的区域分开记录（每块瓦片最多 4 个，`dirtyFrames_`，超出时合并成一个包住全部的矩形）；面积之和达到瓦片面积一半时返回 false 且不改动，调用方改为整块失效。`renderDirtyFrame` 复制一次旧像素，再对每个区域分别裁剪、清空并调用一次绘制回调。
- `Tile::renderDirtyFrame(scale, inverseScale, drawingBlock)`：
  ```cpp
  image_ = PurgeableImage::copyingPixels(image_, [&](CGContext* context) {
    CGContextConcatCTM(context, {.a = scale, .d = -scale, .tx = -frame.x.start, .ty = frame.y.end});
    const CGRect dirtyRectangle = Rect<CGFloat>{dirtyFrame_}*inverseScale;
    CGContextClipToRect(context, dirtyRectangle);
    CGContextClearRect(context, dirtyRectangle);
    drawingBlock(context, dirtyRectangle, &isCancelled_);
  });
  ```
  这里在工作线程上执行，旧图像仍被图层内容引用。`copyingPixels` 返回空图像时改为整块 `render`。
- `display()` 经 `renderDisplayTile` 在工作线程上绘制：带待重画区域的瓦片先试 `renderDirtyFrame`，失败再整块 `render`。完成后在主线程上，带待重画区域的瓦片清空待重画区域、`clearLayerImage()`，再 `setLayerImage()`。
- `invalidateRect` 的取整：`start = floor(x * scale)`，`end = ceil(x * scale)`，再夹到层像素范围；整块失效路径沿用同一结果。
- `removeTileLayer(tile)`：瓦片有待重画区域时先 `tile.image_ = PurgeableImage()` 并清空待重画区域，保证没有图层的瓦片不带过期像素。
- `layout()`：`invalidateRect` 记下有瓦片被标成待重画时（`mayHaveDirtyTilesOutsideTheVisibleArea_`），确定新的可见瓦片后遍历保留图层的区域，把仍带待重画区域但已不可见的瓦片整块失效。这样即使失效发生在滚动之后、布局之前（`visibleBounds_` 还是旧的），可视区外的图层也不会继续显示旧像素。
- `moveContents`：`tile->tempCGImage_ = tile->hasDirtyFrame() ? nullptr : tile->image_.createCGImage();` 带待重画区域的瓦片视为缺失来源，其目标区域重新绘制；结束时被回收的瓦片清空待重画区域。
- `resizeTiles`：复用判断改为 `tile && !tile->hasDirtyFrame() && tile->tryMakeNonPurgeableUntilNextCGImageIsCreated()`。

### 分条绘制

- 横带数：`bandsPerTile = clamp(ceil(2 * activeProcessorCount / displayTileCount), 1, tileHeight / 64)`；可见瓦片数不少于可用核数时为 1，即退回现在的按瓦片并行。
- 对横带 `[r0, r1)`（从瓦片顶部数的像素行），上下文高度为 `r1 - r0`，CTM 为 `{.a = scale, .d = -scale, .tx = -frame.x.start, .ty = frame.y.start + r1}`，传给回调的矩形是 `{frame.x, frame.y.start + r0 .. frame.y.start + r1} * inverseScale`。`r1` 等于瓦片高度时与现在整块绘制的 CTM 相同。
- 横带边界对齐整像素，像素覆盖率与整块绘制一致；跨边界的阴影、模糊等效果与现有的瓦片边界有同样的限制。

### 预渲染调度

```cpp
struct PrerenderSlot {
  Tile* tile;
  CFTimeInterval startTimestamp;
};
static constexpr Int maximumPrerenderTaskCount = 4;
PrerenderSlot prerenderSlots_[maximumPrerenderTaskCount];
static Int prerenderTaskLimit(); // clamp(activeProcessorCount / 2, 2, 4)
Point<SInt> prerenderDirection_;  // sign of the last nonzero visible-bounds center delta per axis
```

- `schedulePrerenderTasks()`：遍历槽位，已完成的任务释放槽位；对每个空槽位，纵向方向非零且纵向扇区未完成时用 `findTileToPrerender(..., prerenderDirection_.x, ..., prerenderDirection_.y, false)` 找下一块；找不到就标记该扇区完成，再试横向扇区；都找不到就停止。`findTileToPrerender` 已经跳过带任务或带图层的瓦片，所以同一块不会被重复启动。
- 完成回调：`TiledLayer` 在启动任务时传入
  ```objc
  __weak STUTiledLayer* const weakLayer = self;
  dispatch_block_t completion = ^{
    dispatch_async(dispatch_get_main_queue(), ^{ [weakLayer stu_prerenderTaskDidFinish]; });
  };
  ```
  `prerenderTaskDidFinish()` 在应用未进入后台、且仍有未完成扇区时调用 `setNeedsLayout()`；`needsLayout_` 标记保证一轮 run loop 内只布局一次。
- `display()` 收集落进 `visibleTileRect_` 的槽位，按 `startTimestamp` 排序后逐个 `awaitTaskAndSetLayerImage()`。
- `clearPrerenderTilePointer`、`abandonTileIfUsedByTaskElseMakeItPurgeableOrDeleteIt`、`isTileUsedByTask` 改为在槽位中查找并清空；`resizeTiles` 清空全部槽位。

## 替代方案考量

- **叠加小图层做局部重绘**：把失效区域画成一张小图，盖在瓦片图层上，之后再合并。否决：小实验表明复制整块旧位图只要约 1.1 ms，叠加方案还需要管理补丁图层的生命周期与合并时机，复杂度不值得。
- **直接改写现有缓冲区**：省去复制。否决：缓冲区正被图层内容中的 `CGImage` 引用，`CGImage` 不可变，Core Animation 可能已经复制或正在读取，结果是不更新或画面撕裂。
- **缩小自动模式的瓦片尺寸**：让失效与首帧天然更细。否决：基准显示小瓦片的单块开销更高（小模式重内容首帧 49.4 ms，比单线程还慢），预渲染吞吐也更差。
- **缓冲区复用池**：可把局部重绘从约 1.1 ms 降到约 0.27 ms。推迟：需要先定池的大小与内存压力下的回收策略，作为后续提案。
- **用定时器推动预渲染续排**：否决：空闲时也会唤醒，浪费能耗；完成回调只在有工作时触发。
- **不限制预渲染并发数**：否决：会与主线程同步绘制、宿主应用自身争抢 CPU。

## 影响

### 源码兼容性（source compatibility）

纯新增，没有公开接口变化。行为变化：绘制回调可能收到比一块瓦片更小的矩形（局部重绘、横带），调用次数增多；回调本就需要线程安全，并且只需画好给定矩形。只按瓦片缓存状态、假定 `rect` 等于整块瓦片的调用方需要检查，但画出界的内容会被裁剪，结果仍然正确。

### ABI 兼容性（条件项）

本库以 `binaryTarget` 二进制分发，并开启了 `BUILD_LIBRARY_FOR_DISTRIBUTION`。公开的 Objective-C 接口与类布局不变（实现全部在 `.mm` 中的 C++ `TiledLayer` 里，通过 PIMPL 隐藏）；新增的 `-stu_prerenderTaskDidFinish` 是私有方法，不在公开头文件中。没有协议或枚举变化。

### 下游影响

- 本仓库：`STUTiledLayer` 框架、`STUTiledLayerTests`；Example 无需改动，但它的 Redraw 与 Compare 演示能直接看到效果。
- 下游仓库：FormMaster 通过 SPM 依赖（`from: "1.1.1"`），发布新版本后自动获得改进，无需改代码。

### 文档与示例

`STUTiledLayer.h` 的两处文档注释、`README.md` 的 Usage、`CLAUDE.md` 的基准用法与预渲染描述；落地时判断是否需要实现说明。

## API 演进与废弃策略

没有被替代或废弃的 API。行为改进按 semver 发布为次版本（1.2.0）。

## 落地步骤

1. **基准进仓库（已完成）** —— 改动地图：`Benchmarks/TiledLayerBenchmark.swift`、`Scripts/run-benchmark.sh`、`CLAUDE.md`、`docs/README.md`、本提案
   - 依赖：无
   - 行为（脚本输出，没有单元测试）：一条命令输出两种负载、四种模式的首帧、三种滚动速度与改一格三项；帧与帧之间运行主 run loop
   - 验收：`DEVELOPER_DIR=… queued-build Scripts/run-benchmark.sh <产物目录>` → 退出码 0，输出轻、重两种负载下四种模式的首帧、三种滚动速度、改一格三项，数值与「前期调研」的基线同一量级
   - 证据：`DEVELOPER_DIR=/Applications/Xcode-26.6.0.app/Contents/Developer queued-build Scripts/run-benchmark.sh /Volumes/DerivedData/Agents.noindex/claude/DerivedData/STUTiledLayer-Benchmark` → 退出码 0。确定性指标与基线一致：自动模式改一格 `redrawn area per edit 295.7 cells`，小模式轻内容 5000 点每秒 `drawn synchronously 13.1 screens (1281 calls)`。计时偏慢约两成（如自动模式轻内容改一格 `median 4.55 ms`、重内容 `median 14.54 ms`），运行开始时 1 分钟负载为 47。这次编出的程序另存为 `TiledLayerBenchmark-Baseline`，后续步骤与它前后紧挨着运行比较
2. **瓦片内局部重绘（已完成）** —— 改动地图：`PurgeableImage`（`copyingPixels`）、`Tile` 待重画区域、`invalidateRect`、`layout` / `display`、`removeTileLayer` / `moveContents` / `resizeTiles`、`STUTiledLayer.h`、`README.md`、测试支持与 `PartialRedrawTests`
   - 依赖：步骤 1
   - 行为：`redrawingOneCellDrawsOnlyThatCell`；`partialRedrawMatchesFullRedraw`（整像素、半像素、跨瓦片、透明内容）；`invalidatingMostOfATileRedrawsTheWholeTile`；`invalidatingBeforeMovingDoesNotReuseStalePixels`；`tileLosingItsLayerDiscardsPendingRedraw`；`offscreenCachedTileIsDiscarded`；`resizingTilesAfterAnInvalidationDoesNotReuseStalePixels`；`memoryPressureDiscardsPendingRedrawOfHiddenTiles`（这两条由第 1 轮自审补上）；`redrawingTwoCellsBeforeDisplayDrawsOnlyThoseCells`；`invalidatedTileOutsideTheVisibleAreaIsCleared`（这两条由第 2 轮自审补上）；`invalidatingBeforeTheLayoutOfAScrollClearsTilesThatLeftTheView`（第 3 轮自审补上）；`distantRectanglesInOneTileAreDrawnSeparately`；`manyScatteredRectanglesMatchFullRedraw`（这两条在用户反馈 iOS 问题后补上）
   - 验收：`queued-build swift-xcode-build test …` 全部通过；基准中自动模式「改一格」轻、重内容中位数都 ≤ 2 ms，平均每次重画 ≤ 4 格
   - 证据：先写的 `redrawingOneCellDrawsOnlyThatCell` 与 `partialRedrawMatchesFullRedraw` 在改动前失败（`drawnArea → 65536.0`，即整块 256×256 瓦片）；改动后 `DEVELOPER_DIR=…Xcode-26.6.0… queued-build swift-xcode-build test --scheme STUTiledLayerTests …` → 退出码 0，`tests: 22 passed, 0 failed`。基准（`Scripts/run-benchmark.sh … modes=automatic` 与基线程序前后运行，1 分钟负载约 7）：重画面积从 `295.7 cells` 降到 `1.0 cells`；轻内容中位数 4.41 → 1.61 ms，重内容 14.81 → 2.55 ms。重内容那次排在同一进程的首帧与滚动之后；单独运行 `workloads=heavy` / `light` 各两次为 1.21、1.54 ms 与 1.37、1.36 ms，均 ≤ 2 ms
3. **分条并行绘制（已否决：实测变慢）** —— 改动地图：`PurgeableImage`（分配构造与 `drawRows`）、`Tile::renderRows`、`display`、`BandedRenderingTests`
   - 依赖：步骤 2（两者都改 `display()` 的工作项）
   - 行为：`bandedDisplayMatchesSingleBandDisplay`；`largeVisibleTilesAreSplitIntoRowBands`；`manyVisibleTilesAreNotSplit`
   - 验收：测试全部通过；基准中自动模式重内容首帧中位数 ≤ 12 ms（基线 21.2 ms），轻内容 ≤ 4 ms（基线 5.1 ms）
   - 证据：未通过。实现后 25 个测试全部通过（分条结果与一次画完逐字节一致，含 2 倍像素与半透明内容），但基准与基线程序前后运行（1 分钟负载 6 到 9）时首帧变慢：自动模式重内容 47.64 ms 对基线 30.29 ms，轻内容 6.35 ms 对 5.72 ms；大瓦片模式重内容 37.41 ms 对 30.43 ms。原因见「前期调研」中的多线程绘制小实验：文字绘制不随线程数扩展，分条只增加了跨带重复绘制。实现留在本地分支 `spike/rendering-performance-banded-drawing`，功能分支已退回第 2 步完成时的状态；用户决定放弃这一步，实验分支在正式收尾时删除
4. **预渲染调度（已完成）** —— 改动地图：预渲染成员与函数、`startPrerenderTask` 完成回调、`-stu_prerenderTaskDidFinish`、`CLAUDE.md`、`PrerenderSchedulingTests`
   - 依赖：步骤 1
   - 行为：`severalPrerenderTasksRunConcurrentlyWhileScrollingVertically`；`prerenderingContinuesAfterScrollingStopsUntilTheSectorIsComplete`（含「补完后停止、不越界」的断言）；`displayAwaitsEveryVisiblePrerenderTask`；`invalidationDoesNotRestartPrerendering`；`resizingTilesDoesNotRestartPrerendering`；`memoryPressureStopsPrerendering`（后三条由第 1 轮自审补上）
   - 验收：测试全部通过；基准中小模式轻内容 5000 点每秒的同步绘制 ≤ 3 屏（基线 13.1），中模式重内容 15000 点每秒超过 8.3 ms 的帧 ≤ 10 / 360（基线 81）；自动模式各项不劣于基线
   - 证据：先写的三个调度测试（`severalPrerenderTasks…`、`prerenderingContinues…`、`displayAwaits…`）在改动前全部超时失败（旧调度在首次显示后不再预渲染）；改动后 `queued-build swift-xcode-build test …` → 退出码 0，当时 `tests: 25 passed, 0 failed`，连跑三遍结果相同（自审之后的最终结果见检查点 C1）。完整基准与基线程序前后运行（1 分钟负载约 8）：小模式轻内容 5000 点每秒同步绘制 13.1 → 1.0 屏，超过 8.3 ms 的帧 11 → 0；中模式重内容 15000 点每秒超时帧 25 → 0、同步绘制 42.9 → 0.4 屏；全部模式、全部速度都没有超过 8.3 ms 的帧；自动模式滚动不变（同步绘制 0 屏）。同一次运行中首帧变慢（自动模式重内容 22.8 → 49.0 ms），原因是首帧测量连续创建图层，上一个图层开始的后台预渲染与下一个图层的首帧争用 CoreText；基准改为每次首帧前先等 0.5 秒后，用同一份基准代码链接两个框架交替运行三轮，首帧中位数（轻·自动、轻·大、重·自动、重·大）新版 8.06 / 5.62 / 28.42 / 32.58 ms，基线 11.92 / 5.22 / 33.64 / 34.93 ms，没有稳定差异

C1. **检查点：已实现的优化合起来没有回归（已完成）** —— 依赖：步骤 2、4（步骤 3 暂停）
   - 验收：完整测试通过；iOS 模拟器版框架编译通过；完整基准跑一遍，与基线逐项对比，除上述改进项外其余项不劣于基线（超出噪声的差异逐条说明）
   - 证据：以最终代码（三轮自审修复之后）为准：完整测试连跑两遍均 `tests: 33 passed, 0 failed`；`queued-build swift-xcode-build build --scheme STUTiledLayer --platform ios-simulator …` → `BUILD SUCCEEDED`。完整基准与基线程序（同一份基准代码链接改动前的框架）前后运行，1 分钟负载 8 到 11：改一格在所有模式下都只重画 `1.0 cells`（基线 12.4 到 295.7），自动模式轻内容 4.27 → 1.78 ms、重内容 15.62 → 1.70 ms；中模式重内容 15000 点每秒超过 8.3 ms 的帧 111 → 0；小模式轻内容 5000 点每秒同步绘制 13.1 → 1.0 屏；自动模式滚动仍无同步绘制。首帧有升有降，对小、中模式重内容再交替运行两轮（负载 11 到 15），新版 78.4 / 51.6 与 40.8 / 47.7 ms，基线 55.3 / 56.8 与 48.0 / 40.5 ms，没有一致方向，判为噪声。步骤 3 未实现，不在本检查点内

## 决策日志

| 日期 | 变更 | 说明 |
|------|------|------|
| 2026-12-07 | Created as Draft | 基准显示改一个格子会重画整块瓦片（4 到 15 ms），小、中瓦片模式快速滚动时退回主线程同步绘制，首帧并行度受瓦片数量限制；用户选择做全部三项优化，并把基准放进仓库 |
| 2026-12-07 | 可选工序 | 用了带验收、做小实验，没用独立方案对比 |
| 2026-12-07 | 小实验结论 | 复制旧位图再只画失效矩形约 1.1 ms，与内容复杂度无关，采用复制方案，否决叠加小图层；缓冲区复用池留作后续 |
| 2026-12-07 | 澄清提问 | 没有答案不同就要推翻方案的问题，未提问；采用的假设写进简报，用户可以推翻 |
| 2026-12-07 | Accepted | 用户批准，开始实现 |
| 2026-12-07 | 实现方式 | 在当前会话实现，照提案逐步跑验收并写证据；功能分支与 main 都只留在本地、不推送，因为 main 上已有两个用户决定暂不推送的提交 |
| 2026-12-07 | 基准比较方式 | 计时受机器负载影响明显（同一基准在负载 47 时慢约两成），后续验收让改动前编出的基线程序与新程序前后紧挨着运行再比较；重画面积与调用次数不受负载影响 |
| 2026-12-07 | 局部重绘的实现细节 | 方法名取 `canRedrawPartially` / `tryAddDirtyFrame`，替换图层内容直接在 `display()` 里做，没有单独的 `replaceLayerImage`；提案正文已同步。后续可用缓冲区复用或 `vm_copy` 写时复制进一步省掉约 1 ms 的分配与复制，留作后续 |
| 2026-12-07 | 分条并行绘制暂停 | 实现后首帧反而变慢（重内容 47.6 ms 对基线 30.3 ms）；小实验表明文字绘制不随线程数扩展。实现存入本地分支 `spike/rendering-performance-banded-drawing`，功能分支退回第 2 步；是否放弃这一步待用户决定 |
| 2026-12-07 | 预渲染并发数 | 同一原因下，更多并发的后台文字绘制不会提高吞吐，还可能与主线程的同步绘制争用；第 4 步的收益主要来自完成后续排，并发上限按基准实测再定 |
| 2026-12-07 | 显示后也安排预渲染 | 实现时发现 `layout()` 在还有可见瓦片要同步绘制时提前返回、不安排预渲染；快速滚动或小瓦片时几乎每帧都会露出新瓦片，预渲染因此几乎排不上，这正是基线里小、中瓦片模式退回同步绘制的主因。`display()` 画完可见瓦片后补一次 `schedulePrerenderTasks()`，属提案方向内的细节 |
| 2026-12-07 | 首次显示后即开始预渲染 | 首次布局时可见区域中心从原点移开，算作一次向右下的移动；配合上一条，首次显示后会把下方、以及图层比可视区宽时右侧的预渲染区域（各为可视区两倍范围内）补完。工作量有界，换来打开文档后向下滚动时不再同步绘制 |
| 2026-12-07 | 预渲染并发数维持 2 到 4 | 后台文字绘制与主线程的同步绘制会争用 CoreText，但滚动基准中所有模式、所有速度都没有超过 8.3 ms 的帧，同步绘制大幅减少；单独测量时首帧也没有稳定差异，所以保留提案的上限 |
| 2026-12-07 | 基准的首帧测量互相隔离 | 连续创建图层时，上一个图层留下的后台预渲染会拖慢下一个图层的首帧（自动模式重内容 22.8 → 49.0 ms），这测的是两次显示的重叠而不是首帧本身；改为每次首帧前先等 0.5 秒 |
| 2026-12-07 | 第 1 轮自审 | 8 条发现。修复两条本分支引入的问题并各补复现测试：内容失效后立即重启预渲染，下一次失效要等这些任务（`invalidationDoesNotRestartPrerendering`，修前失败：失效后多启动 4 个任务）；内存回收后续排立刻重新占用内存（`memoryPressureStopsPrerendering`，修前失败：回收后又启动 32 个）。横向排查同类时又发现瓦片重排后同样会重启预渲染，拖动改窗口宽度时每帧都要等待（`resizingTilesDoesNotRestartPrerendering`，修前失败：重排后又启动 32 个）。三处都改为清空记住的滚动方向。补上 `resizeTiles` 与内存回收两条局部重绘路径的守护测试；修正提案的行为名、成员名、首次显示预渲染的范围描述，同步 `CLAUDE.md` 与网页版 |
| 2026-12-07 | 第 2 轮自审 | 4 条新发现，第 1 轮的 8 条复核为已修好或拒绝成立。修复一条：可视区外仍保留图层的瓦片被局部失效后会继续显示旧像素，截图或动画滚动时可能露出；改为只对与可见区域相交的瓦片做局部重绘，回归测试 `invalidatedTileOutsideTheVisibleAreaIsCleared`（修前失败）。判断可见用 `visibleBounds_`，并以 `redrawingTwoCellsBeforeDisplayDrawsOnlyThoseCells` 守住同一帧连改两格仍是局部重绘。同步 `CLAUDE.md` 的测试说明与行数，证据里的测试总数在收尾时更新。位图分配失败时续排会反复重试同一块瓦片：无法在测试里构造，判为不修，记入 `docs/review-decisions.md` |
| 2026-12-07 | 第 3 轮自审 | 5 条新发现；复核第 2 轮时，「可视区外的瓦片不再显示旧像素」判为没修好：宿主已经滚动、还没重新布局时就局部失效，刚滚出可视区的瓦片仍会被标成待重画。已修：`layout()` 确定新的可见瓦片后，把保留图层区域里仍带待重画区域、但已不可见的瓦片整块失效（只在确实有过局部失效时检查）；回归测试 `invalidatingBeforeTheLayoutOfAScrollClearsTilesThatLeftTheView`，修前失败。头文件改为说明同一块瓦片的多处失效会合并成一个包住它们的矩形。证据按最终代码更新，网页版重新生成。标题仍写 Draft（项目约定落地时编号）。第 3 轮的修复没有经过第 4 轮复审，按规范第 3 轮后结束 |
| 2026-12-07 | 实现完成，待用户看过后收尾 | 步骤 1、2、4 与检查点完成，步骤 3 暂停待定。文档判断：头文件、README、`CLAUDE.md` 已同步；新增 `docs/review-decisions.md`；暂不另写实现说明；没有引入需要登记的新术语 |
| 2026-12-08 | 分条并行绘制否决 | 用户决定放弃第 3 步：表格内容以文字为主，文字绘制不随线程数扩展，切条只增加跨带重复绘制，首帧实测变慢。实验分支 `spike/rendering-performance-banded-drawing` 在正式收尾时删除 |
| 2026-12-08 | 同一瓦片内分开记录多个待重画区域 | 用户反馈 iOS 上 Redraw 演示没有操作时瓦片也在不停重画。复现到的机制：同一块瓦片里的多处失效原先合并成一个包住它们的矩形，相距较远时这个矩形超过瓦片面积一半，便退回整块重画，时钟每秒刷新都会连带重画无关的格子；iPad 一类的宽瓦片上，时钟格 (1,1) 与 (3,4) 会落进同一块瓦片。改为每块瓦片分开记录最多 4 个互不相邻的区域，面积之和过半才整块重画。回归测试 `distantRectanglesInOneTileAreDrawnSeparately`（修前失败：回调收到整块 1024×512），守护测试 `manyScatteredRectanglesMatchFullRedraw`。按 iPhone 的瓦片尺寸推算不会出现这种合并，用户看到的是否就是这一处，还需要在 iOS 上确认 |
| 2026-12-08 | Redraw 演示改为按重画请求计数 | 用户在 iOS 上看到时钟格每秒计数加 2、数字上下半截对不上，以为一直在重画。原因在演示：它在绘制回调里计数，跨两块瓦片的格子每次刷新会被两块各画一次，库的行为没有问题（iPhone 18 Pro 与 iPad Pro 11 英寸模拟器上静止时只有时钟格重画）。用户批准改演示：在计时器与点击请求重画时计数，绘制回调只读取。代价是计数不再反映库实际调用绘制回调的次数，示例设计文档里「计数证明未改动的瓦片没有重画」的用途随之取消 |
| 2026-12-08 | Implemented | 用户确认收尾，功能分支已合进 `main`。步骤 1、2、4 与检查点 C1 完成，步骤 3 否决，实验分支 `spike/rendering-performance-banded-drawing` 已删除。最终代码上 `queued-build swift-xcode-build test --scheme STUTiledLayerTests …`（Xcode 26.6）→ 退出码 0，`tests: 35 passed, 0 failed`。项目的设计文档按日期命名、不编号，所以文件名不变，标题去掉 Draft 前缀。后续项：缓冲区复用池或 `vm_copy` 写时复制，可再省掉局部重绘约 1 ms 的分配与复制。文档判断：不另写实现说明（理由见头部「配套文档」）；项目没有术语表，本提案也没有引入需要登记的新术语 |

# AppKit 下的可见区域追踪

配套设计文档：[AppKit compatibility design](../superpowers/specs/2026-03-25-appkit-compatibility-design.md)。本文记录实际实现与设计的差异，以及维护时在代码里看不出来的几条事实。

## 可见区域怎么算

`LayerVisibleBoundsObserver` 从 tiled layer 的直接父图层一路向上记录父图层链，并对每个父图层做 KVO（键值观察）：任何一个改变「父图层坐标如何映射到 tiled layer」的属性变化，都会让 tiled layer 重新布局。观察的属性是 `masksToBounds`、`bounds`、`position`、`sublayerTransform`、`geometryFlipped`、`zPosition`、`anchorPoint`、`anchorPointZ`、`transform`，以及父子关系本身（`sublayers` 或 `mask`）。

遇到 `masksToBounds` 为真的 `NSClipView` 图层（iOS 上是 `UIScrollView`）就把它当作根，不再向上追踪。可见区域等于根的 `bounds` 依次与途中每个裁剪图层的 `bounds` 求交，每一步都先换算到该裁剪图层的坐标系，最后换算到 tiled layer。

已实测（macOS 27.2，Xcode 26.6 工具链）：`NSClipView` 滚动时，变化的是 clip view 图层的 `bounds.origin`，document view 图层的 `position` 保持不变；clip view 图层的 `masksToBounds` 为真。所以滚动由根图层的 `bounds` KVO 驱动，不需要额外的滚动通知。

## 与设计的差异

**宿主视图的翻转状态取自最近的视图。** 设计第 3a 节要求取「最近的 view-backed 图层」。最初的实现从根往下找，取到的是窗口最外层视图；而且父图层链在 `NSClipView` 处结束时会提前返回，根本不更新翻转状态。结果是：默认不翻转的 `NSView` 作为 `NSScrollView` 的 document view 时，瓦片会上下颠倒地拼出来。现在从直接父图层往上找第一个视图，链在滚动根处结束时也照常更新。

**取消设计第 3c 节的手动翻转。** 宿主视图不翻转时，tiled layer 设 `geometryFlipped = YES`，让自身坐标系变成左上原点。Core Animation 在 `convertRect:toLayer:` 换算到这个图层时会把它自身的 `geometryFlipped` 一并算进去：把 100×100 父图层底部 10 点高的条带换算到一个翻转的同尺寸子图层，得到 `y = 90`；不翻转时得到 `y = 0`。所以算出的可见区域已经是左上原点；设计里再做一次 `size - y` 会把它镜像到另一端，渲染错误的瓦片行。现在不再手动翻转。`CALayer.h` 中 `contentsAreFlipped` 的说明（翻转计数「from the receiver up to and including」根容器）也印证了这一点。

**内存压力监视器必须强引用它的 source。** GCD（Grand Central Dispatch）在 source 的最后一个外部引用释放后会给它打上 `DQF_RELEASED` 标记并注销，效果等同于取消（见 libdispatch `src/source.c` 中对 `DSF_CANCELED | DQF_RELEASED` 的处理）。在 ARC 下只把 source 放在 `dispatch_once` 块的局部变量里，块结束它就被注销，内存压力通知从未发出。现在 source 存在一个静态变量里，`+isMonitoring` 报告它是否仍处于注册状态。

## 一并修复的旧问题

这两处来自 STULabel 原始实现，两个平台都受影响：

- KVO 列表把 `bounds` 写了两次、漏掉了 `position`，中间图层只移动不改尺寸时不会触发重新布局。顺带补上了同样影响换算的 `sublayerTransform` 与 `geometryFlipped`。
- 遇到中间的裁剪图层时，换算结果被丢弃，而且目标写成了 tiled layer 本身，导致求交在错误的坐标系里进行，面积缩放也被重复累乘。根图层已滚动、内部又有裁剪容器时，可见区域会偏移甚至为空。

## 回归测试

- `VisibleBoundsTrackingTests.unflippedDocumentViewInScrollView`：不翻转的 document view 滚到顶部时，瓦片覆盖可见区域且内容顺序正确。
- `VisibleBoundsTrackingTests.hostViewFlipStateComesFromNearestView`：宿主视图与外层容器翻转状态相反时，以宿主视图为准。
- `VisibleBoundsTrackingTests.clippingContainerInsideScrolledRoot`：已滚动的根图层里有裁剪容器时，容器内瓦片全部显示。
- `VisibleBoundsTrackingTests.ancestorGeometryChangeRequestsLayout`：父图层改变 `position`、`sublayerTransform`、`geometryFlipped` 都会请求重新布局。
- `MemoryPressureMonitorTests.memoryPressureSourceStaysRegistered`：创建 tiled layer 之后，内存压力 source 仍处于注册状态。真实的内存压力事件无法在测试里触发，所以只验证 source 没有被注销。

测试用每 16 点一段、红色通道编码段号的内容绘制，从瓦片缓存位图的首行和末行读出段号，再与瓦片在宿主视图中的位置比对。

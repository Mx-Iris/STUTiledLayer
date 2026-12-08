# 审查已裁决清单

代码审查中判定为误报或不修的发现，以及当时的理由。之后的审查先对照这里：理由仍成立的条目不再重报，新证据推翻理由时重新裁决并更新本条。

| 发现 | 裁决 | 理由 | 日期 |
|---|---|---|---|
| `STUTiledLayer/STUTiledLayer.mm` · `schedulePrerenderTasks` / `getTileToPrerenderAt`：预渲染任务若因位图分配失败（`PurgeableImage` 为空）而没有产出图像，续排会反复选中并重画同一块瓦片，直到滚动之外的事件清空方向 | 不修 | 只在 `NSPurgeableData` 分配或 `CGBitmapContextCreate` 失败时出现，正常条件下无法构造，也写不出能变红的测试；旧调度在这种情况下同样会在每次滚动时重试。真实出现分配失败时进程已处于极端内存状态，内存压力通知会清空方向、停止续排 | 2026-12-07 |
| `docs/superpowers/specs/2026-12-08-stu-foundation.md` 第 1 行：提案状态已是 In Progress，标题仍以 `Draft -` 开头 | 不改 | 本项目的设计文档按日期命名、不编号，标题的 `Draft -` 前缀在落地（Implemented）时去掉，渲染性能提案就是这样处理的；进行中保留前缀与项目惯例一致，文档索引另行写明进度 | 2026-12-08 |
| STUFoundation `Sources/STUFoundation/include/stu/ThreadLocalAllocator.hpp` 第 14 行：`#if !TARGET_OS_SIMULATOR \|\| TARGET_RT_64_BIT` 原本经 STULabel 的 `Common.hpp` 引入 `TargetConditionals.h`，换成具体头文件后可能未定义而按 0 求值 | 误报 | 只引用这个头文件、并在缺少 `TARGET_OS_SIMULATOR` 时 `#error` 的纯 C++ 文件用 `clang++ -fsyntax-only` 编译通过：现在的编译器会预先定义 `TARGET_OS_` 宏。即使未定义，错误结果也只出现在 32 位模拟器上，本包支持的平台都没有 | 2026-12-08 |

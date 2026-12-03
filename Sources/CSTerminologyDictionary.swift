import Foundation

/// Lightweight on-device computer-science terminology dictionary & post-processor.
/// Ensures offline Apple Translation also understands ambiguous CS terms like "segment", "thread", "hook", "flush", etc.
enum CSTerminologyDictionary {
    /// High-frequency CS terms whose everyday meanings often mislead general-purpose NMT engines.
    private static let entries: [String: String] = [
        // Systems / Memory / OS / Architecture
        "segment": "段 / 内存段 / 报文段（CS：如代码段、数据段、内存分段或 TCP 传输层报文段）",
        "segmentation": "分段 / 内存分段（或图像分割）",
        "segmentation fault": "段错误（非法访问未分配或受保护的内存段，简称 segfault）",
        "segfault": "段错误（内存非法访问导致进程崩溃）",
        "thread": "线程（操作系统调度的最小执行单元）",
        "process": "进程（操作系统资源分配的基本单位）",
        "stack": "栈 / 调用栈（LIFO 后进先出结构，或技术栈）",
        "heap": "堆（动态内存分配区域，或优先队列数据结构）",
        "frame": "栈帧 / 数据帧（调用栈帧、网络链路层帧或渲染帧）",
        "handle": "句柄（操作系统用于间接引用内核资源/窗口/文件的标识符）",
        "bus": "总线（计算机硬件间传输数据/地址/控制信号的通道，或事件总线）",
        "register": "寄存器（CPU 内部极高速的临时存储单元）",
        "pipeline": "流水线 / 管道（CPU 指令流水线、CI/CD 流程或数据处理管道）",
        "daemon": "守护进程（在后台持续运行的系统服务进程）",
        "orphan": "孤儿进程（父进程先退出后被系统接管的子进程）",
        "zombie": "僵尸进程（已终止但父进程尚未回收退出状态的进程）",
        "mutex": "互斥锁（保证同一时刻只有一个线程访问共享资源的锁）",
        "semaphore": "信号量（用于多线程/多进程并发同步与限流的计数器）",
        "deadlock": "死锁（多个线程互相等待对方释放锁而永久阻塞）",
        "livelock": "活锁（线程不断重试却无法推进执行的状态）",
        "race condition": "竞态条件（结果依赖多线程/异步事件不可控执行顺序的并发缺陷）",
        "starvation": "饥饿（线程长期无法获得 CPU 或锁资源）",
        "context switch": "上下文切换（CPU 保存当前线程状态并切换到另一线程的开销）",
        "interrupt": "中断（硬件或软件向 CPU 发出的异步事件通知）",
        "syscall": "系统调用（用户态程序请求操作系统内核服务的接口）",
        "kernel": "内核（操作系统核心，管理硬件、内存与进程调度；或 GPU 计算核）",
        "page": "内存页（虚拟内存管理的基本定长块，通常 4KB/16KB）",
        "page fault": "缺页中断 / 缺页异常（访问尚未映射到物理内存的虚拟页）",
        "swap": "交换空间 / 内存交换（将不活跃内存页换出到磁盘以腾出物理内存）",
        "buffer": "缓冲区（临时存放 I/O 或流式数据的内存区域）",
        "flush": "刷新缓冲区（强制将缓冲数据立即写入磁盘、网络或输出流）",
        "pipe": "管道（进程间单向通信或将前序命令输出传入后续命令的通道）",
        "fork": "派生 / 分叉（创建子进程，或在 Git 中复刻仓库）",
        "yield": "让出执行权 / 生成（协程或生成器暂停并产出值，或线程让出 CPU）",
        "sandbox": "沙盒（隔离程序权限与文件访问的安全运行环境）",
        "pointer": "指针（存储另一变量内存地址的变量）",
        "dereference": "解引用（通过指针访问其指向的内存值）",
        "reference": "引用（对象的别名或内存地址指向）",
        "overflow": "溢出（数值超出类型范围或写入超出缓冲区边界）",
        "underflow": "下溢（数值小到无法表示，或从空栈/空队列弹出）",
        "garbage collection": "垃圾回收（GC，运行时自动回收不再被引用的堆内存）",
        "memory leak": "内存泄漏（不再使用的内存未被释放，导致占用持续增长）",
        "endian": "字节序（多字节数据在内存中的排列顺序，分大端/小端）",

        // Networking / Distributed Systems / Backend
        "socket": "套接字（网络通信端点的编程抽象，绑定 IP 与端口）",
        "packet": "数据包 / 分组（网络层传输的基本数据单元）",
        "payload": "有效载荷 / 负载（请求体或数据包中除协议头外的实际业务数据）",
        "header": "请求头 / 报文头（协议或 HTTP 携带的元数据字段）",
        "endpoint": "端点 / 接口地址（API 或网络服务对外暴露的访问路径）",
        "middleware": "中间件（位于请求与核心业务处理之间的拦截/通用处理层）",
        "webhook": "网络钩子（事件发生时由服务端主动回调的 HTTP 推送接口）",
        "polling": "轮询（客户端按固定间隔反复向服务端查询更新）",
        "latency": "延迟（单次请求从发出到收到响应的耗时）",
        "throughput": "吞吐量（单位时间内系统成功处理的请求或数据量）",
        "bandwidth": "带宽（单位时间内通道可传输的最大数据速率）",
        "backpressure": "背压（下游处理不过来时向上游反馈降速的流控机制）",
        "idempotent": "幂等（同一操作执行一次与重复执行多次的结果完全一致）",
        "idempotency": "幂等性（重复请求不会产生额外副作用的特性）",
        "sharding": "分片（将数据水平拆分存储到多个节点以扩展容量与吞吐）",
        "shard": "分片（水平切分后的单个数据分区节点）",
        "partition": "分区（将数据集、表或集群网络按规则切分）",
        "replica": "副本（用于容灾备份或读扩展的数据拷贝节点）",
        "consensus": "共识（分布式节点就同一状态或日志顺序达成一致的协议，如 Raft）",
        "canary": "金丝雀发布 / 灰度发布（先向极小比例流量发布新版本以验证风险）",
        "rollback": "回滚（将数据库事务或线上发布恢复到先前稳定状态）",
        "fallback": "降级 / 回退策略（主路径失败或超时时自动切换到的兜底方案）",
        "circuit breaker": "熔断器（下游持续故障时快速失败以防雪崩的保护机制）",
        "rate limit": "限流（限制单位时间内的请求频次以保护服务）",
        "ingress": "入站流量 / 入口网关（进入集群或服务的网络流量路由）",
        "egress": "出站流量（从集群或服务发往外部的网络流量）",
        "sidecar": "边车（与主应用容器并肩部署、负责代理/日志/监控的辅助容器）",
        "marshal": "序列化 / 编组（将内存对象转换为可传输或存储的字节流）",
        "marshalling": "序列化 / 编组（内存对象与传输格式之间的转换）",
        "unmarshal": "反序列化 / 解组（将字节流或 JSON 还原为内存对象）",
        "serialization": "序列化（将数据结构或对象状态转为可存储/网络传输的格式）",
        "schema": "模式 / 结构定义（数据库表结构或 API/JSON 的字段类型规范）",
        "migration": "迁移（数据库表结构版本升级，或代码/系统架构升级）",
        "eviction": "缓存驱逐 / 淘汰（缓存满时按 LRU 等策略移除旧条目）",
        "invalidation": "缓存失效（主动清除或标记过期缓存以防读到脏数据）",
        "stale": "陈旧的 / 过期的（缓存或状态已落后于最新数据源）",
        "upstream": "上游（数据或请求的来源服务、原仓库或前置依赖）",
        "downstream": "下游（消费输出或被当前服务调用的后续依赖）",

        // Programming Languages / Compilers / Frontend / Tooling
        "closure": "闭包（捕获并记住其定义时词法作用域变量的函数）",
        "hook": "钩子（拦截事件/生命周期的回调点，或 React Hook 状态逻辑复用函数）",
        "hydrate": "水合 / 注水（前端将服务端渲染的静态 HTML 绑定事件与状态使其可交互）",
        "hydration": "水合 / 注水（SSR 静态页面在客户端接管并激活交互的过程）",
        "map": "映射 / 字典 / map 方法（键值对数据结构，或对集合逐项转换的高阶函数）",
        "reduce": "归约（将集合元素按累积函数折叠为单个结果的高阶函数）",
        "filter": "过滤（按条件筛选集合元素，或请求过滤器）",
        "debounce": "防抖（连续触发事件时，仅在停止触发满一定时间后执行一次）",
        "throttle": "节流（高频触发时，按固定时间间隔最多执行一次）",
        "promise": "Promise / 异步期约（表示异步操作未来完成或失败结果的对象）",
        "future": "Future / 异步结果占位符（表示尚未计算完成的异步值）",
        "coroutine": "协程（可挂起和恢复的轻量级用户态并发执行单元）",
        "callback": "回调函数（作为参数传入、在特定事件或异步任务完成时被调用的函数）",
        "token": "令牌 / 词元（身份鉴权凭证、词法分析最小单元或大模型计费文本单元）",
        "slice": "切片（对数组或底层连续内存一段区间的动态视图）",
        "tuple": "元组（固定长度、可包含不同类型元素的有序组合）",
        "enum": "枚举（一组具名常量或带关联值的代数数据类型）",
        "trait": "特征 / Trait（类似接口，定义类型可共享的行为契约）",
        "generic": "泛型（允许函数或类型以类型参数编写，兼顾复用与类型安全）",
        "polymorphism": "多态（同一接口在不同具体类型上表现出不同实现行为）",
        "immutable": "不可变的（创建后状态不可修改，利于并发安全与状态追踪）",
        "mutable": "可变的（创建后允许原地修改其值或状态）",
        "boilerplate": "样板代码（在多处重复书写、结构固定但信息量低的模板代码）",
        "polyfill": "垫片 / 兼容补丁（在旧浏览器或环境中补齐新标准 API 的代码）",
        "shim": "兼容层 / 垫片（拦截并适配旧接口与新环境差异的薄封装层）",
        "stub": "桩代码 / 测试桩（返回预设固定结果以替代真实依赖的简易替身）",
        "mock": "模拟对象（测试中用于替代外部依赖并验证调用行为的替身）",
        "fixture": "测试夹具（自动化测试运行前准备好的固定数据与环境状态）",
        "lint": "代码静态检查（通过 Linter 自动发现语法隐患、风格问题与潜在缺陷）",
        "bundle": "打包产物 / 应用包（前端合并压缩后的资源包，或 macOS .app 目录包）",
        "chunk": "代码块 / 分块（打包拆分后的按需加载模块，或流式传输的数据块）",
        "tree shaking": "摇树优化（打包阶段通过静态分析剔除未被引用的死代码）",
        "transpile": "转译（将一种高级语言/新语法编译为另一种同级语言或旧版语法）",
        "runtime": "运行时（程序执行期间提供内存管理、调度与标准库支持的底层环境）",
        "linker": "链接器（将多个目标文件与库合并解析符号并生成可执行文件的工具）",
        "symbol": "符号（编译与链接中代表函数、变量地址的标识名称）",
        "sourcemap": "源码映射（将压缩混淆后的线上代码行号映射回原始源码的文件）",
        "invariant": "不变量（程序执行前后必须始终成立的约束条件）",
        "regression": "回归问题 / 回归测试（新改动意外破坏原本正常的功能）",
        "deprecated": "已弃用（旧接口仍暂时保留但不再推荐，未来版本可能移除）",
        "deprecation": "弃用（标记旧功能即将淘汰的过程）",
        "workaround": "变通方案 / 临时绕过方案（在根本问题修复前的权宜解法）",
        "hotfix": "热修复 / 紧急补丁（跳过常规排期直接修复线上严重故障的补丁）",
        "refactor": "重构（在不改变外部行为的前提下优化代码内部结构）",
        "breaking change": "破坏性变更（不向后兼容的接口或行为修改，升级需改代码）",
        "commit": "提交（Git 中记录一次代码变更快照，或数据库事务确认落盘）",
        "branch": "分支（版本控制中的独立开发线，或 CPU 条件跳转分支）",
        "merge": "合并（将另一分支的提交记录整合到当前分支）",
        "rebase": "变基（将当前分支提交重新应用到目标基底提交之上以保持线性历史）",
        "stash": "暂存 / 储藏（临时保存未提交的工作区改动以便切换分支）",
        "cherry-pick": "拣选提交（将指定某条或几条提交单独复制到当前分支）",
        "nit": "小建议 / 吹毛求疵（Code Review 中不阻塞合并的轻微风格意见）",
        "lgtm": "看起来没问题，同意合并（Looks Good To Me，Code Review 常用语）",

        // AI / ML
        "quantization": "量化（降低模型权重精度如 FP16→4-bit，以减少显存占用并提速）",
        "inference": "推理（使用训练好的模型对新输入进行前向计算并生成结果）",
        "embedding": "向量嵌入（将文本/图像映射为表达语义关系的低维稠密向量）",
        "tensor": "张量（深度学习中承载权重与特征的多维数值数组）",
        "epoch": "训练轮次（模型完整遍历一遍整个训练数据集的过程）",
        "batch": "批次（单次前向/反向传播并行处理的一组样本）",
        "checkpoint": "检查点（训练中途保存的模型权重与状态快照，或数据库日志点）",
        "hallucination": "幻觉（大模型一本正经地编造不存在的事实或 API）",
        "context window": "上下文窗口（模型单次推理能同时处理的输入与输出 Token 总上限）",
        "fine-tuning": "微调（在预训练模型基础上用特定领域数据继续训练以适配任务）",
        "prompt": "提示词（输入给大模型的指令、上下文或问题描述）",
    ]

    /// Direct offline lookup for single CS terms / short technical phrases.
    /// Supports basic lowercase + simple plural normalization (e.g., "segments" -> "segment").
    static func lookupTerm(_ raw: String) -> String? {
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]{}\"'`"))
            .lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)

        guard !normalized.isEmpty, normalized.count <= 32 else { return nil }

        if let hit = entries[normalized] {
            return hit
        }

        // Handle simple English plurals: segments -> segment, threads -> thread, proxies -> proxy
        if normalized.hasSuffix("ies"), normalized.count > 4 {
            let singular = String(normalized.dropLast(3)) + "y"
            if let hit = entries[singular] { return hit }
        }
        if normalized.hasSuffix("es"), normalized.count > 3 {
            let singular = String(normalized.dropLast(2))
            if let hit = entries[singular] { return hit }
        }
        if normalized.hasSuffix("s"), !normalized.hasSuffix("ss"), normalized.count > 3 {
            let singular = String(normalized.dropLast(1))
            if let hit = entries[singular] { return hit }
        }

        return nil
    }

    /// Safe, high-precision post-processing for well-known Apple NMT CS mistranslations in sentences.
    static func refineOfflineSentence(_ translated: String, original: String) -> String {
        var result = translated
        let origLower = original.lowercased()

        if origLower.contains("race condition") {
            result = result.replacingOccurrences(of: "竞赛条件", with: "竞态条件")
            result = result.replacingOccurrences(of: "竞争条件", with: "竞态条件")
        }
        if origLower.contains("'map'") || origLower.contains("\"map\"") || origLower.contains(".map") {
            result = result.replacingOccurrences(of: "读取“地图”", with: "读取 'map'")
            result = result.replacingOccurrences(of: "读取\"地图\"", with: "读取 'map'")
        }
        if origLower.contains("segmentation fault") {
            result = result.replacingOccurrences(of: "分割故障", with: "段错误")
            result = result.replacingOccurrences(of: "分段故障", with: "段错误")
        }
        if origLower.contains("deadlock") {
            result = result.replacingOccurrences(of: "僵局", with: "死锁")
        }
        if origLower.contains("memory leak") {
            result = result.replacingOccurrences(of: "记忆泄漏", with: "内存泄漏")
        }
        if origLower.contains("daemon") {
            result = result.replacingOccurrences(of: "恶魔", with: "守护进程")
        }
        if origLower.contains("garbage collection") {
            result = result.replacingOccurrences(of: "垃圾收集", with: "垃圾回收")
        }

        return result
    }
}

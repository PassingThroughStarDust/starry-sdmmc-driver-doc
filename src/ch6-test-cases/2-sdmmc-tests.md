# sdmmc-tests 测试套件

本项目提供了完整的 SD 卡驱动测试套件，包含以下结构。

## 3.1 测试框架结构

``` text
sdmmc_tests/
├── src/
│   ├── lib.rs                 # 测试框架入口
│   ├── basic/                 # 基础I/O测试
│   │   ├── basic_io.rs        # 单块/多块读写测试
│   │   ├── edge_cases.rs      # 边界条件测试
│   │   └── error_handling.rs  # 错误处理测试
│   ├── benchmark/             # 性能基准测试
│   │   ├── throughput.rs      # 顺序吞吐量测试
│   │   ├── random_access.rs   # 随机访问性能测试
│   │   └── dma_cpu_mode.rs    # DMA与CPU模式对比
│   ├── concurrency/           # 并发测试
│   │   ├── cache_coherence.rs # 缓存一致性测试
│   │   └── concurrent_stress.rs # 压力测试
│   └── visionfive2/           # VisionFive2平台特定测试
│       ├── sdio_clock_switching.rs # SDIO时钟切换测试
│       ├── interrupt_latency.rs    # 中断延迟测试
│       └── lba48_support.rs        # 48位LBA寻址测试
└── README.md
```

## 3.2 核心类型定义

```rust
// 文件: sdmmc_tests/src/lib.rs

/// 块大小常量（标准SD卡块大小）
pub const BLOCK_SIZE: usize = 512;

/// 测试结果类型
pub type TestResult<T = ()> = Result<T, TestError>;

/// 测试错误类型
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TestError {
    ReadError,        // 块设备读错误
    WriteError,       // 块设备写错误
    DataMismatch,     // 数据校验失败
    InvalidBlock,     // 无效块地址
    Timeout,          // 设备超时
    AssertionFailed,  // 断言失败
    Unsupported,      // 不支持的操作
    IoError,          // 通用I/O错误
}

/// 性能测试统计信息
#[derive(Debug, Default, Clone)]
pub struct TestStats {
    pub bytes_transferred: u64,  // 传输字节数
    pub elapsed_nanos: u64,      // 耗时（纳秒）
    pub operations: u64,         // 操作次数
    pub errors: u64,             // 错误次数
}

impl TestStats {
    /// 计算吞吐量 (MB/s)
    pub fn throughput_mbps(&self) -> f64 {
        if self.elapsed_nanos == 0 {
            return 0.0;
        }
        let bytes = self.bytes_transferred as f64;
        let seconds = self.elapsed_nanos as f64 / 1_000_000_000.0;
        bytes / seconds / (1024.0 * 1024.0)
    }

    /// 计算IOPS
    pub fn iops(&self) -> f64 {
        if self.elapsed_nanos == 0 {
            return 0.0;
        }
        let seconds = self.elapsed_nanos as f64 / 1_000_000_000.0;
        self.operations as f64 / seconds
    }
}
```

## 3.3 块设备抽象接口

```rust
// 文件: sdmmc_tests/src/basic/basic_io.rs

/// 块设备操作Trait（测试用抽象）
pub trait BlockDevice {
    /// 从设备读取单个块
    fn read_block(&mut self, block_id: u64, buf: &mut [u8]) -> TestResult;
    /// 向设备写入单个块
    fn write_block(&mut self, block_id: u64, buf: &[u8]) -> TestResult;
    /// 获取设备总块数
    fn num_blocks(&self) -> u64;
    /// 获取块大小
    fn block_size(&self) -> usize;
    /// 刷新待写数据
    fn flush(&mut self) -> TestResult;
}
```

## 3.4 基础I/O测试

### 3.4.1 测试用例概览

```rust
// 文件: sdmmc_tests/src/basic/mod.rs

/// 运行所有基础测试
pub fn run_all_basic_tests() -> TestResult {
    log::info!("[Basic] Running single block read test...");
    single_block_read()?;
    
    log::info!("[Basic] Running single block write test...");
    single_block_write()?;
    
    log::info!("[Basic] Running multi-block read test...");
    multi_block_read()?;
    
    log::info!("[Basic] Running multi-block write test...");
    multi_block_write()?;
    
    log::info!("[Basic] Running read-write verification test...");
    read_write_verify()?;
    
    log::info!("[Basic] Running edge case tests...");
    run_edge_case_tests()?;
    
    log::info!("[Basic] Running error handling tests...");
    run_error_handling_tests()?;
    
    Ok(())
}
```

### 3.4.2 读写验证实现

```rust
// 文件: sdmmc_tests/src/basic/basic_io.rs

/// 测试块地址（使用安全测试区域）
const TEST_BLOCK_START: u64 = 0x1000;
/// 多块测试的块数
const MULTI_BLOCK_COUNT: usize = 16;

/// 生成测试数据模式
fn generate_test_pattern(block_id: u64, size: usize) -> Vec<u8> {
    let mut pattern = vec![0u8; size];
    for (i, byte) in pattern.iter_mut().enumerate() {
        // 基于块ID和字节位置创建唯一模式
        *byte = ((block_id as usize + i) & 0xFF) as u8;
    }
    pattern
}

/// 验证数据是否匹配预期的测试模式
fn verify_pattern(block_id: u64, data: &[u8]) -> TestResult {
    let expected = generate_test_pattern(block_id, data.len());
    if data == expected.as_slice() {
        Ok(())
    } else {
        log::error!(
            "Data mismatch at block {}: expected {:02x?}..., got {:02x?}...",
            block_id,
            &expected[..8.min(expected.len())],
            &data[..8.min(data.len())]
        );
        Err(TestError::DataMismatch)
    }
}

/// 使用实际块设备运行基础I/O测试
pub fn run_basic_io_with_device<D: BlockDevice>(device: &mut D) -> TestResult {
    log::info!("Running basic I/O tests with device ({} blocks, {} bytes/block)",
        device.num_blocks(), device.block_size());
    
    let block_size = device.block_size();
    
    // 测试单块读取
    let mut buf = vec![0u8; block_size];
    device.read_block(TEST_BLOCK_START, &mut buf)?;
    
    // 测试单块写入
    let pattern = generate_test_pattern(TEST_BLOCK_START, block_size);
    device.write_block(TEST_BLOCK_START, &pattern)?;
    device.flush()?;
    
    // 验证写入数据
    let mut read_buf = vec![0u8; block_size];
    device.read_block(TEST_BLOCK_START, &mut read_buf)?;
    verify_pattern(TEST_BLOCK_START, &read_buf)?;
    
    // 测试多块操作
    for i in 0..MULTI_BLOCK_COUNT {
        let block_id = TEST_BLOCK_START + 1 + i as u64;
        let pattern = generate_test_pattern(block_id, block_size);
        device.write_block(block_id, &pattern)?;
    }
    device.flush()?;
    
    // 验证多块写入
    for i in 0..MULTI_BLOCK_COUNT {
        let block_id = TEST_BLOCK_START + 1 + i as u64;
        device.read_block(block_id, &mut read_buf)?;
        verify_pattern(block_id, &read_buf)?;
    }
    
    Ok(())
}
```

## 3.5 性能基准测试

### 3.5.1 顺序吞吐量测试

```rust
// 文件: sdmmc_tests/src/benchmark/throughput.rs

/// 默认测试块数
const DEFAULT_BLOCK_COUNT: usize = 1024; // 512KB（512字节块）
/// 吞吐量测试起始块
const THROUGHPUT_TEST_START: u64 = 0x10000;

/// 测量顺序读取吞吐量
pub fn measure_sequential_read_throughput<D: BlockDevice>(
    device: &mut D,
    block_count: usize,
    get_time_ns: impl Fn() -> u64,
) -> TestResult<TestStats> {
    let block_size = device.block_size();
    let mut buf = vec![0u8; block_size];
    
    log::info!(
        "Measuring sequential read throughput: {} blocks ({} KB)",
        block_count,
        block_count * block_size / 1024
    );
    
    let start_time = get_time_ns();
    let mut errors = 0u64;
    
    for i in 0..block_count {
        let block_id = THROUGHPUT_TEST_START + i as u64;
        if block_id >= device.num_blocks() {
            break;
        }
        if device.read_block(block_id, &mut buf).is_err() {
            errors += 1;
        }
    }
    
    let end_time = get_time_ns();
    let elapsed = end_time - start_time;
    
    let stats = TestStats {
        bytes_transferred: block_count as u64 * block_size as u64,
        elapsed_nanos: elapsed,
        operations: block_count as u64,
        errors,
    };
    
    log::info!(
        "Sequential read: {:.2} MB/s, {} errors",
        stats.throughput_mbps(),
        stats.errors
    );
    
    Ok(stats)
}

/// 测量顺序写入吞吐量
pub fn measure_sequential_write_throughput<D: BlockDevice>(
    device: &mut D,
    block_count: usize,
    get_time_ns: impl Fn() -> u64,
) -> TestResult<TestStats> {
    let block_size = device.block_size();
    let pattern = vec![0xAAu8; block_size];
    
    let start_time = get_time_ns();
    let mut errors = 0u64;
    
    for i in 0..block_count {
        let block_id = THROUGHPUT_TEST_START + i as u64;
        if block_id >= device.num_blocks() {
            break;
        }
        if device.write_block(block_id, &pattern).is_err() {
            errors += 1;
        }
    }
    device.flush()?;
    
    let end_time = get_time_ns();
    let elapsed = end_time - start_time;
    
    let stats = TestStats {
        bytes_transferred: block_count as u64 * block_size as u64,
        elapsed_nanos: elapsed,
        operations: block_count as u64,
        errors,
    };
    
    Ok(stats)
}
```

### 3.5.2 随机访问测试

```rust
// 文件: sdmmc_tests/src/benchmark/random_access.rs

/// 简单线性同余随机数生成器（用于可复现的"随机"值）
struct SimpleRng {
    state: u64,
}

impl SimpleRng {
    fn new(seed: u64) -> Self {
        Self { state: seed }
    }
    
    fn next(&mut self) -> u64 {
        // LCG参数来自Numerical Recipes
        self.state = self.state
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        self.state
    }
    
    fn next_in_range(&mut self, max: u64) -> u64 {
        self.next() % max
    }
}

/// 测量随机读取性能
pub fn measure_random_read_performance<D: BlockDevice>(
    device: &mut D,
    num_operations: usize,
    get_time_ns: impl Fn() -> u64,
) -> TestResult<TestStats> {
    let block_size = device.block_size();
    let mut buf = vec![0u8; block_size];
    let max_block = RANDOM_TEST_REGION_SIZE.min(device.num_blocks() - RANDOM_TEST_START);
    
    let mut rng = SimpleRng::new(12345); // 固定种子保证可复现性
    let start_time = get_time_ns();
    let mut errors = 0u64;
    
    for _ in 0..num_operations {
        let offset = rng.next_in_range(max_block);
        let block_id = RANDOM_TEST_START + offset;
        
        if device.read_block(block_id, &mut buf).is_err() {
            errors += 1;
        }
    }
    
    let end_time = get_time_ns();
    let elapsed = end_time - start_time;
    
    let stats = TestStats {
        bytes_transferred: num_operations as u64 * block_size as u64,
        elapsed_nanos: elapsed,
        operations: num_operations as u64,
        errors,
    };
    
    log::info!(
        "Random read: {:.2} IOPS, {:.2} MB/s, {} errors",
        stats.iops(),
        stats.throughput_mbps(),
        stats.errors
    );
    
    Ok(stats)
}
```

### 3.5.3 DMA与CPU模式对比

```rust
// 文件: sdmmc_tests/src/benchmark/dma_cpu_mode.rs

/// 传输模式
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TransferMode {
    Cpu,   // CPU方式（PIO）传输
    Dma,   // DMA方式传输
    Auto,  // 驱动自动选择
}

/// 支持模式控制的块设备Trait扩展
pub trait BlockDeviceWithMode: BlockDevice {
    /// 设置传输模式
    fn set_transfer_mode(&mut self, mode: TransferMode);
    /// 获取当前传输模式
    fn get_transfer_mode(&self) -> TransferMode;
    /// 检查是否支持DMA
    fn supports_dma(&self) -> bool;
}

/// DMA与CPU模式对比结果
#[derive(Debug)]
pub struct ModeComparisonResult {
    pub dma_read_mbps: f64,    // DMA读取吞吐量 (MB/s)
    pub dma_write_mbps: f64,   // DMA写入吞吐量 (MB/s)
    pub cpu_read_mbps: f64,    // CPU读取吞吐量 (MB/s)
    pub cpu_write_mbps: f64,   // CPU写入吞吐量 (MB/s)
    pub read_speedup: f64,     // 读取加速比 (DMA/CPU)
    pub write_speedup: f64,    // 写入加速比 (DMA/CPU)
}

impl ModeComparisonResult {
    /// 打印对比摘要
    pub fn print_summary(&self) {
        log::info!("=== DMA vs CPU Mode Comparison ===");
        log::info!("DMA Read:  {:.2} MB/s", self.dma_read_mbps);
        log::info!("CPU Read:  {:.2} MB/s", self.cpu_read_mbps);
        log::info!("Read Speedup: {:.2}x", self.read_speedup);
        log::info!("");
        log::info!("DMA Write: {:.2} MB/s", self.dma_write_mbps);
        log::info!("CPU Write: {:.2} MB/s", self.cpu_write_mbps);
        log::info!("Write Speedup: {:.2}x", self.write_speedup);
    }
}
```

## 3.6 并发与缓存一致性测试

```rust
// 文件: sdmmc_tests/src/concurrency/cache_coherence.rs

/// 测试写入后的可见性
pub fn test_write_visibility<D: BlockDevice>(device: &mut D) -> TestResult {
    log::info!("Testing write visibility after flush");
    
    let block_size = device.block_size();
    let mut read_buf = vec![0u8; block_size];
    
    // 写入已知模式
    let pattern1 = vec![0xAA; block_size];
    device.write_block(CACHE_TEST_BLOCK, &pattern1)?;
    device.flush()?;
    
    // 立即读回
    device.read_block(CACHE_TEST_BLOCK, &mut read_buf)?;
    
    if read_buf != pattern1 {
        log::error!("Write not visible after flush");
        return Err(TestError::DataMismatch);
    }
    
    // 写入不同模式
    let pattern2 = vec![0x55; block_size];
    device.write_block(CACHE_TEST_BLOCK, &pattern2)?;
    device.flush()?;
    
    // 再次读回
    device.read_block(CACHE_TEST_BLOCK, &mut read_buf)?;
    
    if read_buf != pattern2 {
        log::error!("Second write not visible after flush");
        return Err(TestError::DataMismatch);
    }
    
    log::info!("Write visibility test passed");
    Ok(())
}

/// 测试重复读取同一块返回一致数据
pub fn test_read_consistency<D: BlockDevice>(
    device: &mut D, 
    iterations: usize
) -> TestResult {
    let block_size = device.block_size();
    let mut buf1 = vec![0u8; block_size];
    let mut buf2 = vec![0u8; block_size];
    
    // 首次读取获取基线
    device.read_block(CACHE_TEST_BLOCK, &mut buf1)?;
    
    for i in 0..iterations {
        device.read_block(CACHE_TEST_BLOCK, &mut buf2)?;
        
        if buf1 != buf2 {
            log::error!("Read consistency failed at iteration {}", i);
            return Err(TestError::DataMismatch);
        }
    }
    
    Ok(())
}
```

## 3.7 VisionFive2平台特定测试

### 3.7.1 SDIO时钟切换测试

```rust
// 文件: sdmmc_tests/src/visionfive2/sdio_clock_switching.rs

/// JH7110上可用的SDIO时钟频率
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SdioClockFreq {
    Identify = 400_000,       // 400 KHz - 识别模式
    DefaultSpeed = 25_000_000, // 25 MHz - 默认速度(DS)
    HighSpeed = 50_000_000,    // 50 MHz - 高速(HS)
    Sdr50 = 100_000_000,       // 100 MHz - SDR50
    Sdr104 = 200_000_000,      // 200 MHz - SDR104
}

/// VisionFive2块设备扩展Trait（含时钟控制）
pub trait VisionFive2BlockDevice: BlockDevice {
    /// 设置SDIO时钟频率
    fn set_clock_freq(&mut self, freq: SdioClockFreq) -> TestResult;
    /// 获取当前SDIO时钟频率
    fn get_clock_freq(&self) -> SdioClockFreq;
    /// 检查卡是否支持指定速度模式
    fn supports_speed_mode(&self, freq: SdioClockFreq) -> bool;
}

/// 测试时钟切换（不进行数据传输）
pub fn test_clock_switching<D: VisionFive2BlockDevice>(device: &mut D) -> TestResult {
    log::info!("Testing SDIO clock frequency switching");
    
    let frequencies = [
        SdioClockFreq::DefaultSpeed,
        SdioClockFreq::HighSpeed,
        SdioClockFreq::Sdr50,
    ];
    
    for &freq in &frequencies {
        if device.supports_speed_mode(freq) {
            log::debug!("Switching to {}", freq);
            device.set_clock_freq(freq)?;
            
            let actual = device.get_clock_freq();
            if actual != freq {
                log::warn!("Clock frequency mismatch: expected {}, got {}", freq, actual);
            }
        } else {
            log::debug!("Speed mode {} not supported by card", freq);
        }
    }
    
    // 返回默认速度
    device.set_clock_freq(SdioClockFreq::DefaultSpeed)?;
    
    Ok(())
}
```

## 4. 测试块地址分配

为避免损坏文件系统数据，测试使用预定义的块地址区域：

| 测试类别 | 块地址范围 | 用途 |
| --------- | ----------- | ------ |
| 基础I/O | 0x1000-0x2000 | 单块/多块测试 |
| 边界测试 | 0x2000-0x4000 | 边界条件测试 |
| 吞吐量测试 | 0x10000-0x20000 | 顺序基准测试 |
| 随机访问 | 0x20000-0x30000 | 随机I/O测试 |
| DMA/CPU对比 | 0x30000-0x40000 | 模式对比测试 |
| 缓存一致性 | 0x40000-0x50000 | 缓存测试 |
| 压力测试 | 0x50000-0x60000 | 并发访问测试 |
| VF2测试 | 0x60000-0x80000 | 平台特定测试 |

## 5. 使用示例

### 5.1 运行所有测试

```rust
// 文件: sdmmc_tests/src/lib.rs

/// 运行所有测试并返回摘要
pub fn run_all_tests() -> TestResult {
    log::info!("=== Starting SD/MMC Driver Tests ===");

    log::info!("--- Running Basic I/O Tests ---");
    basic::run_all_basic_tests()?;

    log::info!("--- Running Benchmark Tests ---");
    benchmark::run_all_benchmarks()?;

    log::info!("--- Running Concurrency Tests ---");
    concurrency::run_all_concurrency_tests()?;

    #[cfg(feature = "vf2")]
    {
        log::info!("--- Running VisionFive2 Specific Tests ---");
        visionfive2::run_all_vf2_tests()?;
    }

    log::info!("=== All SD/MMC Driver Tests Passed ===");
    Ok(())
}
```

### 5.2 集成到StarryOS

```rust
// 在StarryOS应用中
extern crate sdmmc_tests;

fn main() {
    // 初始化日志
    axlog::init();
    
    // 运行所有SD/MMC测试
    if let Err(e) = sdmmc_tests::run_all_tests() {
        log::error!("SD/MMC tests failed: {:?}", e);
    }
}
```

### 5.3 单独运行特定测试

```rust
use sdmmc_tests::basic::{BlockDevice, run_basic_io_with_device};
use sdmmc_tests::benchmark::run_sequential_throughput_with_device;

// 实现BlockDevice trait
impl BlockDevice for MyDriver {
    fn read_block(&mut self, block_id: u64, buf: &mut [u8]) -> sdmmc_tests::TestResult {
        // 实现读取逻辑
    }
    
    fn write_block(&mut self, block_id: u64, buf: &[u8]) -> sdmmc_tests::TestResult {
        // 实现写入逻辑
    }
    
    fn num_blocks(&self) -> u64 {
        // 返回设备容量
    }
    
    fn block_size(&self) -> usize {
        512  // 标准SD块大小
    }
    
    fn flush(&mut self) -> sdmmc_tests::TestResult {
        // 确保写入持久化
    }
}

fn run_tests(driver: &mut MyDriver) {
    // 运行基础I/O测试
    run_basic_io_with_device(driver).expect("Basic I/O tests failed");
    
    // 运行吞吐量基准测试
    let get_time = || axhal::time::monotonic_time_nanos();
    let (read_stats, write_stats) = run_sequential_throughput_with_device(
        driver, 
        1024,  // 测试块数
        get_time
    ).expect("Throughput test failed");
    
    log::info!("Read: {:.2} MB/s, Write: {:.2} MB/s", 
        read_stats.throughput_mbps(),
        write_stats.throughput_mbps());
}
```

## 6. 预期性能指标

### 6.1 VisionFive2典型性能

| 测试项目 | 预期结果 |
| --------- | --------- |
| 顺序读取 | 10-25 MB/s |
| 顺序写入 | 5-15 MB/s |
| 随机读取IOPS | 500-2000 |
| 随机写入IOPS | 100-500 |
| 中断延迟 | 50-500 µs |

### 6.2 测试输出示例

``` test
=== Starting SD/MMC Driver Tests ===
--- Running Basic I/O Tests ---
[Basic] Running single block read test...
[Basic] Single block read test passed
[Basic] Running single block write test...
[Basic] Single block write test passed
...
--- Running Benchmark Tests ---
[Benchmark] Sequential read: 15.32 MB/s, write: 8.45 MB/s
[Benchmark] Random read IOPS: 1234.56, write IOPS: 456.78
...
=== All SD/MMC Driver Tests Passed ===
```

## 7. 故障排查

### 7.1 常见问题

1. **特定块测试失败**
   - 确保测试块范围不与使用的分区重叠
   - 检查SD卡是否有坏扇区

2. **吞吐量低**
   - 验证DMA是否启用
   - 检查SD卡速度等级（推荐Class 10或更高）
   - 确保电压水平正确

3. **缓存一致性测试失败**
   - 检查DMA缓存管理代码
   - 确保在DMA传输前后正确刷新缓存

4. **时钟切换失败（VisionFive2）**
   - 确认SD卡支持目标速度模式
   - 检查SoC时钟配置

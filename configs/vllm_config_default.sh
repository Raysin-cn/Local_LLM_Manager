#!/bin/bash
# =====================================================
# vLLM默认配置文件 - Bash配置格式
# 本文件直接被脚本source，无需任何依赖解析
# =====================================================

# ============ 服务基本配置 ============
CONFIG_SERVER_PORT=12345
CONFIG_SERVER_LOG_FILE="./llm_server.log"
CONFIG_SERVER_LOG_MAX_SIZE=100

# ============ 模型加载配置 ============
CONFIG_MODEL_ROOT_DIR="./models"
CONFIG_MODEL_DTYPE="float16"              # float16, float32, bfloat16, int8, int4
CONFIG_MODEL_MAX_MODEL_LEN=40960

# ============ GPU并行配置 ============
CONFIG_PARALLEL_TENSOR_PARALLEL_SIZE=1    # 张量并行大小（1, 2, 4, 8...）
CONFIG_PARALLEL_PIPELINE_PARALLEL_SIZE=1  # 管道并行大小（1, 2, 4...）
CONFIG_PARALLEL_GPU_MEMORY_UTILIZATION=0.95
CONFIG_PARALLEL_DIST_BACKEND="nccl"       # 分布式后端（nccl, gloo）
CONFIG_PARALLEL_ENABLE_MULTI_GPU=false    # 是否启用多GPU推理模式

# ============ GPU设备配置 ============
CONFIG_GPU_AUTO_SELECT=true               # 自动选择最空闲的GPU
CONFIG_GPU_MANUAL_IDX=""                  # 手动指定GPU索引（留空表示自动）
CONFIG_GPU_INDICES=""                     # 多GPU列表（例如: 0,1,2,3，留空表示自动）

# ============ GPU内存优化配置 ============
CONFIG_MEMORY_LOW_MEMORY_MODE=false       # 启用低显存模式
CONFIG_MEMORY_CUSTOM_GPU_MEMORY_UTIL=""   # 自定义显存使用率（留空表示不使用）

# 低显存预设 - 小模型
CONFIG_MEMORY_PRESET_SMALL_PATTERNS="1.7B,1.8B"
CONFIG_MEMORY_PRESET_SMALL_GPU_UTIL=0.4
CONFIG_MEMORY_PRESET_SMALL_MAX_LEN=40960

# 低显存预设 - 中等模型
CONFIG_MEMORY_PRESET_MEDIUM_PATTERNS="2.8B,3B"
CONFIG_MEMORY_PRESET_MEDIUM_GPU_UTIL=0.5
CONFIG_MEMORY_PRESET_MEDIUM_MAX_LEN=40960

# 低显存预设 - 大模型
CONFIG_MEMORY_PRESET_LARGE_PATTERNS="7B,8B"
CONFIG_MEMORY_PRESET_LARGE_GPU_UTIL=0.7
CONFIG_MEMORY_PRESET_LARGE_MAX_LEN=40960

# 低显存预设 - 量化模型
CONFIG_MEMORY_PRESET_QUANTIZED_PATTERNS="Int4,Int8"
CONFIG_MEMORY_PRESET_QUANTIZED_GPU_UTIL=0.6
CONFIG_MEMORY_PRESET_QUANTIZED_MAX_LEN=28448

# 低显存预设 - 默认配置
CONFIG_MEMORY_PRESET_DEFAULT_GPU_UTIL=0.6
CONFIG_MEMORY_PRESET_DEFAULT_MAX_LEN=40960

# ============ vLLM引擎配置 ============
CONFIG_VLLM_ENGINE_VERSION=0               # vLLM引擎版本（0 或 1）
CONFIG_VLLM_ENABLE_AUTO_TOOL_CHOICE=true  # 启用工具调用
CONFIG_VLLM_TOOL_CALL_PARSER="hermes"     # 工具调用解析器

# ============ 块大小配置 ============
CONFIG_BLOCK_SIZE=16                       # KV缓存块大小

# ============ 日志和调试配置 ============
CONFIG_LOGGING_LEVEL="INFO"                # INFO, DEBUG, WARNING, ERROR
CONFIG_LOGGING_VERBOSE=false

# ============ 自动调整配置 ============
CONFIG_AUTO_ADJUST_ENABLE=true             # 根据GPU显存自动调整
CONFIG_AUTO_ADJUST_MIN_GPU_MEMORY_GB=8     # 最小显存要求

# ============ 向后兼容性配置 ============
CONFIG_COMPATIBILITY_PYTHIA_MODEL_ARGS=""
CONFIG_COMPATIBILITY_BASE_MODEL_ARGS=""

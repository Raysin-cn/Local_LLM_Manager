#!/bin/bash

# =============================================
# 本地大语言模型服务管理脚本
# =============================================

# 加载环境变量
if [ -f "$(dirname "$0")/../.env" ]; then
    source "$(dirname "$0")/../.env"
else
    echo -e "\033[0;31m❌ 错误: .env 文件不存在\033[0m"
    exit 1
fi

# 加载默认配置
CONFIG_FILE="$(dirname "$0")/../configs/vllm_config_default.sh"
if [ -f "$CONFIG_FILE" ]; then
    source "$CONFIG_FILE"
else
    echo -e "\033[0;31m❌ 错误: 默认配置文件不存在: $CONFIG_FILE\033[0m"
    exit 1
fi

# 🔧 新增：加载用户配置覆盖（如果存在）
USER_CONFIG_FILE="$(dirname "$0")/../configs/vllm_config_user.sh"
if [ -f "$USER_CONFIG_FILE" ]; then
    source "$USER_CONFIG_FILE"
fi

# 设置vLLM引擎版本
export VLLM_USE_V1=${CONFIG_VLLM_ENGINE_VERSION:-0}

# ====== 初始化运行时变量（从配置或环境变量） ======
# 🔧 修复：先清除旧的环境变量，确保配置文件的值被正确加载
unset TENSOR_PARALLEL_SIZE PIPELINE_PARALLEL_SIZE GPU_MEMORY_UTIL DIST_BACKEND
unset MANUAL_CUDA_IDX GPU_INDICES ENABLE_MULTI_GPU_INFERENCE AUTO_SELECT_GPU
unset LOW_MEMORY_MODE CUSTOM_GPU_MEMORY_UTIL

MODEL_ROOT="${MODEL_ROOT:-$CONFIG_MODEL_ROOT_DIR}"
PORT="${PORT:-$CONFIG_SERVER_PORT}"
DTYPE="${DTYPE:-$CONFIG_MODEL_DTYPE}"
LOG_FILE="${LOG_FILE:-$MODEL_ROOT/$CONFIG_SERVER_LOG_FILE}"
MAX_MODEL_LEN="${MAX_MODEL_LEN:-$CONFIG_MODEL_MAX_MODEL_LEN}"
SELECTED_MODEL=""

# 并行化配置
TENSOR_PARALLEL_SIZE="${TENSOR_PARALLEL_SIZE:-$CONFIG_PARALLEL_TENSOR_PARALLEL_SIZE}"
PIPELINE_PARALLEL_SIZE="${PIPELINE_PARALLEL_SIZE:-$CONFIG_PARALLEL_PIPELINE_PARALLEL_SIZE}"
GPU_MEMORY_UTIL="${GPU_MEMORY_UTIL:-$CONFIG_PARALLEL_GPU_MEMORY_UTILIZATION}"
DIST_BACKEND="${DIST_BACKEND:-$CONFIG_PARALLEL_DIST_BACKEND}"

# GPU配置
MANUAL_CUDA_IDX="${MANUAL_CUDA_IDX:-$CONFIG_GPU_MANUAL_IDX}"
GPU_INDICES="${GPU_INDICES:-$CONFIG_GPU_INDICES}"
ENABLE_MULTI_GPU_INFERENCE="${ENABLE_MULTI_GPU_INFERENCE:-$CONFIG_PARALLEL_ENABLE_MULTI_GPU}"
AUTO_SELECT_GPU="${AUTO_SELECT_GPU:-$CONFIG_GPU_AUTO_SELECT}"

# 内存优化配置
LOW_MEMORY_MODE="${LOW_MEMORY_MODE:-$CONFIG_MEMORY_LOW_MEMORY_MODE}"
CUSTOM_GPU_MEMORY_UTIL="${CUSTOM_GPU_MEMORY_UTIL:-$CONFIG_MEMORY_CUSTOM_GPU_MEMORY_UTIL}"

# vLLM引擎配置
VLLM_ENABLE_AUTO_TOOL_CHOICE="${VLLM_ENABLE_AUTO_TOOL_CHOICE:-$CONFIG_VLLM_ENABLE_AUTO_TOOL_CHOICE}"
VLLM_TOOL_CALL_PARSER="${VLLM_TOOL_CALL_PARSER:-$CONFIG_VLLM_TOOL_CALL_PARSER}"
BLOCK_SIZE="${BLOCK_SIZE:-$CONFIG_BLOCK_SIZE}"

# 处理布尔值：将true/false转换为小写
if [ "$VLLM_ENABLE_AUTO_TOOL_CHOICE" = "true" ] || [ "$VLLM_ENABLE_AUTO_TOOL_CHOICE" = "True" ]; then
    VLLM_ENABLE_AUTO_TOOL_CHOICE_FLAG="--enable-auto-tool-choice"
else
    VLLM_ENABLE_AUTO_TOOL_CHOICE_FLAG=""
fi

# 低显存预设配置
MEMORY_PRESET_SMALL_PATTERNS="${MEMORY_PRESET_SMALL_PATTERNS:-$CONFIG_MEMORY_PRESET_SMALL_PATTERNS}"
MEMORY_PRESET_SMALL_GPU_UTIL="${MEMORY_PRESET_SMALL_GPU_UTIL:-$CONFIG_MEMORY_PRESET_SMALL_GPU_UTIL}"
MEMORY_PRESET_SMALL_MAX_LEN="${MEMORY_PRESET_SMALL_MAX_LEN:-$CONFIG_MEMORY_PRESET_SMALL_MAX_LEN}"
MEMORY_PRESET_MEDIUM_PATTERNS="${MEMORY_PRESET_MEDIUM_PATTERNS:-$CONFIG_MEMORY_PRESET_MEDIUM_PATTERNS}"
MEMORY_PRESET_MEDIUM_GPU_UTIL="${MEMORY_PRESET_MEDIUM_GPU_UTIL:-$CONFIG_MEMORY_PRESET_MEDIUM_GPU_UTIL}"
MEMORY_PRESET_MEDIUM_MAX_LEN="${MEMORY_PRESET_MEDIUM_MAX_LEN:-$CONFIG_MEMORY_PRESET_MEDIUM_MAX_LEN}"
MEMORY_PRESET_LARGE_PATTERNS="${MEMORY_PRESET_LARGE_PATTERNS:-$CONFIG_MEMORY_PRESET_LARGE_PATTERNS}"
MEMORY_PRESET_LARGE_GPU_UTIL="${MEMORY_PRESET_LARGE_GPU_UTIL:-$CONFIG_MEMORY_PRESET_LARGE_GPU_UTIL}"
MEMORY_PRESET_LARGE_MAX_LEN="${MEMORY_PRESET_LARGE_MAX_LEN:-$CONFIG_MEMORY_PRESET_LARGE_MAX_LEN}"
MEMORY_PRESET_QUANTIZED_PATTERNS="${MEMORY_PRESET_QUANTIZED_PATTERNS:-$CONFIG_MEMORY_PRESET_QUANTIZED_PATTERNS}"
MEMORY_PRESET_QUANTIZED_GPU_UTIL="${MEMORY_PRESET_QUANTIZED_GPU_UTIL:-$CONFIG_MEMORY_PRESET_QUANTIZED_GPU_UTIL}"
MEMORY_PRESET_QUANTIZED_MAX_LEN="${MEMORY_PRESET_QUANTIZED_MAX_LEN:-$CONFIG_MEMORY_PRESET_QUANTIZED_MAX_LEN}"
MEMORY_PRESET_DEFAULT_GPU_UTIL="${MEMORY_PRESET_DEFAULT_GPU_UTIL:-$CONFIG_MEMORY_PRESET_DEFAULT_GPU_UTIL}"
MEMORY_PRESET_DEFAULT_MAX_LEN="${MEMORY_PRESET_DEFAULT_MAX_LEN:-$CONFIG_MEMORY_PRESET_DEFAULT_MAX_LEN}"

# 转换为绝对路径
MODEL_ROOT="$(cd "$(dirname "$MODEL_ROOT")" && pwd)/$(basename "$MODEL_ROOT")"
LOG_FILE="$(cd "$(dirname "$LOG_FILE")" && pwd)/$(basename "$LOG_FILE")"

# 使用命令行解析可用的 Python 解释器（在检查时确定）


# ====== 配置验证和修正 ======
# 如果启用了多GPU模式但GPU列表为空，自动禁用多GPU模式
if [ "$ENABLE_MULTI_GPU_INFERENCE" = "true" ] && [ -z "$GPU_INDICES" ]; then
    ENABLE_MULTI_GPU_INFERENCE="false"
fi

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# 函数：检测端口是否被占用（使用ss命令，高效可靠）
check_port_in_use() {
    local port=$1
    local silent=${2:-false}
    
    # 使用 ss 命令检测端口占用（现代系统推荐，通常不需要特殊权限）
    if ss -tuln 2>/dev/null | grep -q ":$port "; then
        [ "$silent" = false ] && echo -e "${YELLOW}检测到端口 $port 被占用${NC}"
        return 0
    fi
    
    # 端口未被占用
    return 1
}

# 函数：获取占用指定端口的进程ID（使用ss命令，高效可靠）
get_port_pid() {
    local port=$1
    
    # 使用 ss 命令获取进程ID
    local pid=$(ss -tulnp 2>/dev/null | grep ":$port " | grep -o 'pid=[0-9]*' | head -1 | cut -d'=' -f2)
    if [ -n "$pid" ]; then
        echo "$pid"
        return 0
    fi
    
    return 1
}

# 函数：显示菜单
show_menu() {
    clear
    echo "============================================="
    echo "🤖 模型服务管理"
    echo "============================================="
    echo "1. 启动模型服务"
    echo "2. 停止模型服务"
    echo "3. 查看服务状态"
    echo "4. 查看服务日志"
    echo "5. GPU配置管理"
    echo "0. 返回上一级"
    echo "============================================="
    echo -n "请选择操作 [0-5]: "
}

# 函数：列出可用模型
list_models() {
    echo "============================================="
    echo "📚 可用模型列表："
    echo "============================================="
    
    echo "当前工作目录: $(pwd)"
    echo "模型根目录: $MODEL_ROOT"
    
    # 直接使用find命令查找模型
    local models=()
    local i=1
    
    while IFS= read -r model_path; do
        model_dir=$(dirname "$model_path")
        model_name=$(basename "$model_dir")
        models[$i]=$model_dir
        echo "$i) $model_name (路径: $model_dir)"
        ((i++))
    done < <(find "$MODEL_ROOT" -maxdepth 2 -name "config.json" 2>/dev/null)
    
    if [ $i -eq 1 ]; then
        echo -e "${YELLOW}⚠️ 未找到任何模型${NC}"
        return 1
    fi
    
    echo "============================================="
    echo -n "请选择要启动的模型 [1-$((i-1))]: "
    
    read -r choice
    
    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -lt "$i" ]; then
        SELECTED_MODEL="${models[$choice]}"
    else
        SELECTED_MODEL=""
    fi
}

# 函数：检查Python解释器
check_python() {
    # 解析可用 Python 命令
    if command -v python >/dev/null 2>&1; then
        PY_CMD="python"
    elif command -v python3 >/dev/null 2>&1; then
        PY_CMD="python3"
    else
        echo -e "${RED}❌ 错误: 未找到可用的 Python 解释器，请安装 python3 并确保在 PATH 中${NC}"
        return 1
    fi

    # 检查必要的包
    if ! "$PY_CMD" -c "import vllm" 2>/dev/null; then
        echo -e "${RED}❌ 错误: vllm包未安装，请先安装必要的依赖 (例如: $PY_CMD -m pip install vllm)${NC}"
        return 1
    fi

    return 0
}

# 获取空闲显存最多的GPU索引
get_best_cuda_idx() {
    local best_idx=0
    local max_free=0
    local count=0
    # 获取每张卡的空闲显存（单位MiB）
    while read -r idx free; do
        if [ "$free" -gt "$max_free" ]; then
            max_free=$free
            best_idx=$idx
        fi
        ((count++))
    done < <(nvidia-smi --query-gpu=index,memory.free --format=csv,noheader,nounits)
    echo $best_idx
}

# 🔧 新增函数：根据所需GPU数量自动选择最空闲的N个GPU
get_best_n_gpus() {
    local n=$1
    local best_gpus=""
    local count=0
    
    # 获取所有GPU及其空闲显存，按空闲显存排序（降序）
    while read -r idx free; do
        best_gpus="${best_gpus}${idx},"
        ((count++))
        if [ "$count" -eq "$n" ]; then
            break
        fi
    done < <(nvidia-smi --query-gpu=index,memory.free --format=csv,noheader,nounits | sort -t',' -k2 -nr)
    
    # 移除末尾逗号
    echo "${best_gpus%,}"
}

# 函数：显示GPU信息
show_gpu_info() {
    echo "============================================="
    echo "🎮 当前GPU状态："
    echo "============================================="
    
    if command -v nvidia-smi &> /dev/null; then
        # 显示GPU列表和状态
        echo "GPU索引 | 型号 | 总显存(MB) | 已用显存(MB) | 空闲显存(MB) | 使用率(%)"
        echo "---------|------|------------|-------------|-------------|----------"
        while read -r line; do
            echo "$line"
        done < <(nvidia-smi --query-gpu=index,name,memory.total,memory.used,memory.free,utilization.gpu --format=csv,noheader,nounits | awk -F', ' '{printf "   %s    | %s | %s | %s | %s | %s\n", $1, $2, $3, $4, $5, $6}')
    else
        echo -e "${YELLOW}⚠️ 未检测到NVIDIA驱动或nvidia-smi命令${NC}"
        return 1
    fi
}

# 函数：验证GPU索引有效性
validate_gpu_idx() {
    local gpu_idx=$1
    if [[ ! "$gpu_idx" =~ ^[0-9]+$ ]]; then
        return 1
    fi
    local gpu_count=$(nvidia-smi --query-gpu=index --format=csv,noheader 2>/dev/null | wc -l)
    [ "$gpu_idx" -ge 0 ] && [ "$gpu_idx" -lt "$gpu_count" ]
}

# 函数：验证显存利用率
validate_memory_util() {
    [[ "$1" =~ ^0\.[1-9][0-9]*$|^1\.0*$ ]]
}

# 函数：验证并行大小
validate_parallel_size() {
    [[ "$1" =~ ^[1-9][0-9]*$ ]]
}

# 函数：验证GPU列表
validate_gpu_list() {
    [[ "$1" =~ ^[0-9,]+$ ]]
}

# 🔧 新增：保存用户配置到文件
save_user_config() {
    local user_config_file="$(dirname "$0")/../configs/vllm_config_user.sh"
    cat > "$user_config_file" << 'EOF'
#!/bin/bash
# ========================================
# 用户自定义配置（通过菜单修改保存）
# 此文件会覆盖 vllm_config_default.sh
# ========================================
EOF
    
    # 添加用户修改的配置
    echo "CONFIG_PARALLEL_TENSOR_PARALLEL_SIZE=$TENSOR_PARALLEL_SIZE" >> "$user_config_file"
    echo "CONFIG_PARALLEL_PIPELINE_PARALLEL_SIZE=$PIPELINE_PARALLEL_SIZE" >> "$user_config_file"
    if [ -n "$GPU_INDICES" ]; then
        echo "CONFIG_GPU_INDICES=\"$GPU_INDICES\"" >> "$user_config_file"
    fi
    if [ -n "$CUSTOM_GPU_MEMORY_UTIL" ]; then
        echo "CONFIG_MEMORY_CUSTOM_GPU_MEMORY_UTIL=\"$CUSTOM_GPU_MEMORY_UTIL\"" >> "$user_config_file"
    fi
    if [ "$LOW_MEMORY_MODE" != "false" ]; then
        echo "CONFIG_MEMORY_LOW_MEMORY_MODE=\"$LOW_MEMORY_MODE\"" >> "$user_config_file"
    fi
}

# 🔧 新增：显示配置来源提示
show_config_source() {
    local user_config_file="$(dirname "$0")/../configs/vllm_config_user.sh"
    echo ""
    echo "╔════════════════════════════════════════════════════╗"
    echo "║           配置来源说明                              ║"
    echo "╚════════════════════════════════════════════════════╝"
    if [ -f "$user_config_file" ]; then
        echo -e "${YELLOW}⚠️ 当前使用 用户自定义配置 (vllm_config_user.sh)${NC}"
        echo "  这些是你通过菜单修改后保存的配置"
        echo "  如要恢复默认配置，请删除: $user_config_file"
    else
        echo -e "${BLUE}ℹ️ 当前使用 默认配置 (vllm_config_default.sh)${NC}"
        echo "  通过'GPU配置管理'菜单修改的配置会被自动保存"
    fi
    echo ""
}

# 函数：快速配置并行参数
configure_parallelism() {
    echo "╔════════════════════════════════════════════════════╗"
    echo "║         分布式推理配置                              ║"
    echo "╚════════════════════════════════════════════════════╝"
    show_gpu_info
    echo ""
    
    # 张量并行
    echo -n "张量并行大小 (当前: $TENSOR_PARALLEL_SIZE) [1-8]: "
    read -r tensor_size
    if validate_parallel_size "$tensor_size"; then
        TENSOR_PARALLEL_SIZE=$tensor_size
        echo -e "${GREEN}✅ 张量并行: $tensor_size${NC}"
    else
        echo -e "${RED}⚠️ 保持原值${NC}"
        return
    fi
    
    # 管道并行
    echo -n "管道并行大小 (当前: $PIPELINE_PARALLEL_SIZE) [1-8]: "
    read -r pipeline_size
    if validate_parallel_size "$pipeline_size"; then
        PIPELINE_PARALLEL_SIZE=$pipeline_size
        echo -e "${GREEN}✅ 管道并行: $pipeline_size${NC}"
    else
        echo -e "${RED}⚠️ 保持原值${NC}"
        return
    fi
    
    # 计算所需GPU数量
    local REQUIRED_GPUS=$((TENSOR_PARALLEL_SIZE * PIPELINE_PARALLEL_SIZE))
    echo ""
    echo -e "${CYAN}📊 所需GPU数量: $REQUIRED_GPUS 个${NC}"
    echo ""
    
    # 提示用户需要设置GPU
    if [ "$REQUIRED_GPUS" -gt 1 ]; then
        echo -e "${YELLOW}⚠️ 注意: 你设置了多GPU并行，请在'选择GPU'菜单中设置相应的GPU列表${NC}"
    fi
    # 自动保存配置
    echo ""
    echo -e "${YELLOW}💾 正在保存配置...${NC}"
    save_user_config
    echo -e "${GREEN}✅ 配置已保存${NC}"
}

# 函数：显示配置摘要
show_config_summary() {
    echo "╔════════════════════════════════════════════════════╗"
    echo "║           当前配置摘要                              ║"
    echo "╚════════════════════════════════════════════════════╝"
    
    # 计算所需GPU数量
    local REQUIRED_GPUS=$((TENSOR_PARALLEL_SIZE * PIPELINE_PARALLEL_SIZE))
    
    # 并行化配置
    echo "📊 并行配置:"
    echo "  ├─ 张量并行大小: ${CYAN}$TENSOR_PARALLEL_SIZE${NC}"
    echo "  ├─ 管道并行大小: ${CYAN}$PIPELINE_PARALLEL_SIZE${NC}"
    echo "  └─ 所需GPU数量: ${YELLOW}$REQUIRED_GPUS${NC}"
    
    # GPU选择模式
    echo ""
    echo "🎮 GPU选择模式:"
    if [ -n "$MANUAL_CUDA_IDX" ]; then
        echo "  └─ ${GREEN}手动指定: GPU $MANUAL_CUDA_IDX${NC}"
    else
        echo "  └─ ${YELLOW}自动选择${NC}"
    fi
    
    # 多GPU配置
    if [ "$REQUIRED_GPUS" -gt 1 ]; then
        if [ -n "$GPU_INDICES" ]; then
            echo ""
            echo "🎮 多GPU配置:"
            echo "  └─ GPU列表: ${GREEN}$GPU_INDICES${NC}"
        else
            echo ""
            echo "🎮 多GPU配置:"
            echo "  └─ ${YELLOW}未设置 (需要设置 $REQUIRED_GPUS 个GPU)${NC}"
        fi
    fi
    
    # 显存配置
    echo ""
    echo "💾 显存配置:"
    if [ -n "$CUSTOM_GPU_MEMORY_UTIL" ]; then
        echo "  └─ ${GREEN}自定义 $CUSTOM_GPU_MEMORY_UTIL${NC}"
    elif [ "$LOW_MEMORY_MODE" = "true" ]; then
        echo "  └─ ${YELLOW}低显存模式${NC}"
    else
        echo "  └─ ${BLUE}高效模式 (0.95)${NC}"
    fi
}

# 函数：GPU配置管理
gpu_config() {
    while true; do
        clear
        show_config_summary
        echo ""
        echo "════════════════════════════════════════════════════"
        echo "1. 查看GPU状态"
        echo "2. 选择GPU (手动/自动)"
        echo "3. 设置显存利用率"
        echo "4. 配置并行化参数"
        echo "5. 切换低显存模式"
        echo "0. 返回上一级"
        echo "════════════════════════════════════════════════════"
        echo -n "请选择 [0-5]: "
        
        read -r opt
        echo ""
        
        case $opt in
            1)
                show_gpu_info
                ;;
            2)
                show_gpu_info
                echo ""
                echo "1. 手动指定GPU"
                echo "2. 自动选择"
                echo -n "请选择 [1-2]: "
                read -r sel
                case $sel in
                    1)
                        local REQUIRED_GPUS=$((TENSOR_PARALLEL_SIZE * PIPELINE_PARALLEL_SIZE))
                        if [ "$REQUIRED_GPUS" -eq 1 ]; then
                            echo -n "输入GPU索引: "
                            read -r idx
                            if validate_gpu_idx "$idx"; then
                                MANUAL_CUDA_IDX=$idx
                                GPU_INDICES=""
                                echo -e "${GREEN}✅ 已设置单GPU模式: GPU $idx${NC}"
                                save_user_config
                            else
                                echo -e "${RED}❌ 无效索引${NC}"
                            fi
                        else
                            echo -n "输入GPU索引列表 (用逗号分隔，需要 $REQUIRED_GPUS 个GPU): "
                            read -r gpus
                            if validate_gpu_list "$gpus"; then
                                local gpu_count=$(echo "$gpus" | tr ',' '\n' | wc -l)
                                if [ "$gpu_count" -eq "$REQUIRED_GPUS" ]; then
                                    MANUAL_CUDA_IDX=""
                                    GPU_INDICES=$gpus
                                    ENABLE_MULTI_GPU_INFERENCE="true"
                                    echo -e "${GREEN}✅ 已设置多GPU模式: $gpus${NC}"
                                    save_user_config
                                else
                                    echo -e "${RED}❌ GPU数量不匹配 (需要 $REQUIRED_GPUS 个，你输入了 $gpu_count 个)${NC}"
                                fi
                            else
                                echo -e "${RED}❌ 无效格式${NC}"
                            fi
                        fi
                        ;;
                    2)
                        local REQUIRED_GPUS=$((TENSOR_PARALLEL_SIZE * PIPELINE_PARALLEL_SIZE))
                        if [ "$REQUIRED_GPUS" -eq 1 ]; then
                            MANUAL_CUDA_IDX=""
                            GPU_INDICES=""
                            ENABLE_MULTI_GPU_INFERENCE="false"
                            save_user_config
                            echo -e "${GREEN}✅ 已设置为自动选择单GPU${NC}"
                        else
                            # 自动选择N个最空闲的GPU
                            GPU_INDICES=$(get_best_n_gpus "$REQUIRED_GPUS")
                            MANUAL_CUDA_IDX=""
                            ENABLE_MULTI_GPU_INFERENCE="true"
                            echo -e "${GREEN}✅ 已自动选择 $REQUIRED_GPUS 个最空闲的GPU: $GPU_INDICES${NC}"
                            save_user_config
                        fi
                        ;;
                esac
                ;;
            3)
                echo "1. 自定义显存使用率"
                echo "2. 使用默认 (0.95)"
                echo -n "请选择 [1-2]: "
                read -r sel
                case $sel in
                    1)
                        echo -n "显存使用率 (0.1-1.0): "
                        read -r util
                        if validate_memory_util "$util"; then
                            CUSTOM_GPU_MEMORY_UTIL=$util
                            echo -e "${GREEN}✅ 已设置 $util${NC}"
                            save_user_config
                        else
                            echo -e "${RED}❌ 无效值${NC}"
                        fi
                        ;;
                    2)
                        CUSTOM_GPU_MEMORY_UTIL=""
                        echo -e "${GREEN}✅ 已重置为默认${NC}"
                        save_user_config
                        ;;
                esac
                ;;
            4)
                configure_parallelism
                ;;
            5)
                if [ "$LOW_MEMORY_MODE" = "true" ]; then
                    LOW_MEMORY_MODE="false"
                    echo -e "${GREEN}✅ 已禁用低显存模式${NC}"
                    save_user_config
                else
                    LOW_MEMORY_MODE="true"
                    echo -e "${GREEN}✅ 已启用低显存模式${NC}"
                    save_user_config
                fi
                ;;
            0)
                break
                ;;
            *)
                echo -e "${RED}❌ 无效选项${NC}"
                ;;
        esac
        
        [ "$opt" != "0" ] && echo -n "按回车继续..." && read -r
    done
}



# 函数：启动服务
start_server() {
    # 检查Python环境
    if ! check_python; then
        return 1
    fi

    # 判断端口占用，如果占用则提示用户检查服务运行情况，调用 nvitop，并中断启动
    if check_port_in_use $PORT; then
        echo -e "${RED}❌ 错误: 端口 $PORT 已被占用${NC}"
        echo -e "${YELLOW}请检查当前是否已有模型服务在运行。${NC}"
        echo -e "${CYAN}你可以使用以下命令查看端口占用进程:${NC}"
        echo -e "${GREEN}ss -tulnp | grep :$PORT${NC}"
        echo -e "${CYAN}或使用以下命令查看GPU进程情况:${NC}"
        echo -e "${GREEN}nvitop${NC}"
        if command -v nvitop >/dev/null 2>&1; then
            echo -e "\n"
        else
            echo -e "${YELLOW}但是未检测到 nvitop，请先安装（pip install nvitop）${NC}"
        fi
        # if command -v nvitop >/dev/null 2>&1; then
        #     nvitop
        # else
        #     echo -e "${YELLOW}未检测到 nvitop，请先安装（pip install nvitop）${NC}"
        # fi
        echo -e "${YELLOW}按回车键返回上一级菜单...${NC}"
        read -r
        return 1
    fi
    
    
    # 获取选择的模型路径
    list_models
    
    # 检查模型路径是否为空或无效
    if [ -z "$SELECTED_MODEL" ] || [ ! -d "$SELECTED_MODEL" ]; then
        echo -e "${RED}❌ 错误: 未选择有效的模型${NC}"
        return 1
    fi
    
    # 提取模型友好名称
    local MODEL_NAME=$(basename "$SELECTED_MODEL")
    
    # 计算所需GPU数量
    local REQUIRED_GPUS=$((TENSOR_PARALLEL_SIZE * PIPELINE_PARALLEL_SIZE))
    
    # 🔧 核心逻辑：根据并行参数确定GPU配置
    if [ "$REQUIRED_GPUS" -eq 1 ]; then
        # 单GPU模式
        if [ -n "$MANUAL_CUDA_IDX" ]; then
            CUDA_IDX="$MANUAL_CUDA_IDX"
            echo "🎮 使用手动指定的GPU: $CUDA_IDX"
        else
            CUDA_IDX=$(get_best_cuda_idx)
            echo "🚀 自动选择空闲显存最大的GPU: $CUDA_IDX"
        fi
        ENABLE_MULTI_GPU_INFERENCE="false"
        GPU_INDICES=""
        export CUDA_VISIBLE_DEVICES=$CUDA_IDX
    else
        # 多GPU模式
        if [ -z "$GPU_INDICES" ]; then
            echo -e "${RED}❌ 错误: 张量并行 ($TENSOR_PARALLEL_SIZE) × 管道并行 ($PIPELINE_PARALLEL_SIZE) = $REQUIRED_GPUS 个GPU${NC}"
            echo -e "${RED}❌ 但未设置GPU列表。请先在'GPU配置管理'中设置相应的GPU列表${NC}"
            echo -e "${YELLOW}按回车键返回...${NC}"
            read -r
            return 1
        fi
        
        # ✅ 新增：验证GPU列表数量是否与并行参数匹配
        local gpu_count=$(echo "$GPU_INDICES" | tr ',' '\n' | wc -l)
        if [ "$gpu_count" -ne "$REQUIRED_GPUS" ]; then
            echo -e "${RED}❌ 错误: GPU数量不匹配!${NC}"
            echo -e "${RED}❌ 需要 $REQUIRED_GPUS 个GPU（张量$TENSOR_PARALLEL_SIZE × 管道$PIPELINE_PARALLEL_SIZE）${NC}"
            echo -e "${RED}❌ 但GPU列表中有 $gpu_count 个GPU: $GPU_INDICES${NC}"
            echo -e "${YELLOW}请先在'GPU配置管理' -> '选择GPU'中重新配置GPU列表${NC}"
            echo -e "${YELLOW}按回车键返回...${NC}"
            read -r
            return 1
        fi
        
        ENABLE_MULTI_GPU_INFERENCE="true"
        echo "🎮 使用多GPU模式，GPU列表: $GPU_INDICES"
        export CUDA_VISIBLE_DEVICES="$GPU_INDICES"
    fi


    # 判断端口占用，如果占用则提示用户检查服务运行情况，调用 nvitop，并中断启动
    if check_port_in_use $PORT; then
        echo -e "${RED}❌ 错误: 端口 $PORT 已被占用${NC}"
        echo -e "${YELLOW}请检查当前是否已有模型服务在运行。${NC}"
        echo -e "${CYAN}你可以使用以下命令查看端口占用进程:${NC}"
        echo -e "${GREEN}ss -tulnp | grep :$PORT${NC}"
        echo -e "${CYAN}或使用 nvitop 检查显卡进程:${NC}"
        if command -v nvitop >/dev/null 2>&1; then
            nvitop
        else
            echo -e "${YELLOW}未检测到 nvitop，请先安装（pip install nvitop）${NC}"
        fi
        echo -e "${YELLOW}按回车键返回上一级菜单...${NC}"
        read -r
        return 1
    fi


    # 启动服务前，删除旧日志文件
    if [ -f "$LOG_FILE" ]; then
        rm -f "$LOG_FILE"
    fi

    
    echo -e "${YELLOW}⏳ 正在启动服务...${NC}"
    echo "🤖 使用Python: $PY_CMD"
    echo "📂 模型名称: $MODEL_NAME"
    echo "📁 模型路径: $SELECTED_MODEL"
    echo "🔌 服务端口: $PORT"
    echo "🎯 模型精度: $DTYPE"
    
    # 启动服务  # tool-call-parser 注意必须使用hermes，兼容Openai模式的tool_calls
    EXTRA_ARGS=""
    # --dtype \"$DTYPE\" \
    # --block-size 16 \
    # --max-model-len $MAX_MODEL_LEN \
    # --enable-reasoning \
    # --reasoning-parser deepseek_r1
    # --chat-template \"$CHAT_TEMPLATE\" CHAT_TEMPLATE="{% for message in messages %}{{ message['content'] }}{% if not loop.last %}\n{% endif %}{% endfor %}"


    
    # 设置显存参数
    local GPU_MEMORY_UTIL
    local FINAL_MAX_MODEL_LEN="$MAX_MODEL_LEN"   # 使用从配置文件加载的值
    
    # 显存使用率优先级: 自定义 > 低利用率模式 > 默认配置
    if [ -n "$CUSTOM_GPU_MEMORY_UTIL" ]; then
        GPU_MEMORY_UTIL="$CUSTOM_GPU_MEMORY_UTIL"
        echo "🔧 显存配置: 使用自定义显存使用率 ${GPU_MEMORY_UTIL}"
    elif [ "$LOW_MEMORY_MODE" = "true" ]; then
        # 低利用率模式：根据模型名称调整参数（使用配置文件中的预设）
        if [[ "$MODEL_NAME" == *"$MEMORY_PRESET_SMALL_PATTERNS"* ]]; then
            GPU_MEMORY_UTIL="$MEMORY_PRESET_SMALL_GPU_UTIL"
            FINAL_MAX_MODEL_LEN="$MEMORY_PRESET_SMALL_MAX_LEN"
            echo "🔧 显存配置: 小模型预设 - GPU利用率: ${GPU_MEMORY_UTIL}, 序列长度: ${FINAL_MAX_MODEL_LEN}"
        elif [[ "$MODEL_NAME" == *"$MEMORY_PRESET_MEDIUM_PATTERNS"* ]]; then
            GPU_MEMORY_UTIL="$MEMORY_PRESET_MEDIUM_GPU_UTIL"
            FINAL_MAX_MODEL_LEN="$MEMORY_PRESET_MEDIUM_MAX_LEN"
            echo "🔧 显存配置: 中等模型预设 - GPU利用率: ${GPU_MEMORY_UTIL}, 序列长度: ${FINAL_MAX_MODEL_LEN}"
        elif [[ "$MODEL_NAME" == *"$MEMORY_PRESET_LARGE_PATTERNS"* ]]; then
            GPU_MEMORY_UTIL="$MEMORY_PRESET_LARGE_GPU_UTIL"
            FINAL_MAX_MODEL_LEN="$MEMORY_PRESET_LARGE_MAX_LEN"
            echo "🔧 显存配置: 大模型预设 - GPU利用率: ${GPU_MEMORY_UTIL}, 序列长度: ${FINAL_MAX_MODEL_LEN}"
        elif [[ "$MODEL_NAME" == *"$MEMORY_PRESET_QUANTIZED_PATTERNS"* ]]; then
            GPU_MEMORY_UTIL="$MEMORY_PRESET_QUANTIZED_GPU_UTIL"
            FINAL_MAX_MODEL_LEN="$MEMORY_PRESET_QUANTIZED_MAX_LEN"
            echo "🔧 显存配置: 量化模型预设 - GPU利用率: ${GPU_MEMORY_UTIL}, 序列长度: ${FINAL_MAX_MODEL_LEN}"
        else
            GPU_MEMORY_UTIL="$MEMORY_PRESET_DEFAULT_GPU_UTIL"
            FINAL_MAX_MODEL_LEN="$MEMORY_PRESET_DEFAULT_MAX_LEN"
            echo "🔧 显存配置: 默认预设 - GPU利用率: ${GPU_MEMORY_UTIL}, 序列长度: ${FINAL_MAX_MODEL_LEN}"
        fi
    else
        # 使用默认配置文件中的GPU显存利用率
        GPU_MEMORY_UTIL="$CONFIG_PARALLEL_GPU_MEMORY_UTILIZATION"
        echo "🔧 显存配置: 使用默认配置 - GPU利用率: ${GPU_MEMORY_UTIL} (${CONFIG_PARALLEL_GPU_MEMORY_UTILIZATION}), 序列长度: ${FINAL_MAX_MODEL_LEN}"
    fi
    
    EXTRA_ARGS="$EXTRA_ARGS --max-model-len $FINAL_MAX_MODEL_LEN"
    echo "📏 最大序列长度: $FINAL_MAX_MODEL_LEN"
    
    # ====== 显示最终推理配置 ======
    echo ""
    if [ "$REQUIRED_GPUS" -gt 1 ]; then
        echo "📦 分布式推理配置:"
        echo "  ✅ 多GPU推理模式"
        echo "  📊 张量并行大小: $TENSOR_PARALLEL_SIZE"
        echo "  📊 管道并行大小: $PIPELINE_PARALLEL_SIZE"
        echo "  🎮 使用GPU列表: $GPU_INDICES"
    else
        echo "📦 单GPU推理配置:"
        echo "  ✅ 单GPU模式"
        echo "  🎮 使用GPU: $CUDA_IDX"
    fi
    
    #NOTE  关于tool_calling的配置，参考https://vllm.hyper.ai/docs/features/tool_calling/
    # 为确保日志文件对其他用户可写，临时设置 umask 为 000，再恢复
    OLD_UMASK=$(umask)
    umask 000
    eval "$PY_CMD -m vllm.entrypoints.openai.api_server \
        --model \"$SELECTED_MODEL\" \
        --served-model-name \"$MODEL_NAME\" \
        --port \"$PORT\" \
        --dtype \"$DTYPE\" \
        --tensor-parallel-size $TENSOR_PARALLEL_SIZE \
        --pipeline-parallel-size $PIPELINE_PARALLEL_SIZE \
        --gpu-memory-utilization $GPU_MEMORY_UTIL \
        --block-size $BLOCK_SIZE \
        $VLLM_ENABLE_AUTO_TOOL_CHOICE_FLAG \
        --tool-call-parser $VLLM_TOOL_CALL_PARSER \
        $EXTRA_ARGS \
        > \"$LOG_FILE\" 2>&1 &"
    umask "$OLD_UMASK"
    sleep 10
    if check_port_in_use $PORT true; then
        echo -e "${GREEN}✅ 模型服务启动成功！${NC}"
        echo "🤖 模型名称: $MODEL_NAME"
        echo "🌐 服务地址: http://localhost:$PORT"
        echo "🎯 日志文件: $LOG_FILE${NC}"
        echo "🔑 API Key: 任意字符串"
    else
        echo -e "${YELLOW}⚠️ 启动时间过长 或 服务启动失败，请检查日志文件: $LOG_FILE${NC}"
        echo -e "${RED}⚠️ 注意一定要通过日志来判断服务是否正常启动，使用Ctrl+左键点击以跳转打开日志文件：$LOG_FILE${NC}"
    fi
}

# 函数：停止服务
stop_server() {
    local PID=$(get_port_pid $PORT)
    
    if [ -z "$PID" ]; then
        echo -e "${YELLOW}⚠️ 未发现运行中的服务${NC}"
        return 0
    fi
    
    echo -e "${YELLOW}⏳ 正在停止服务 (PID: $PID)...${NC}"
    
    kill $PID
    sleep 2
    
    if kill -0 $PID 2>/dev/null; then
        echo -e "${YELLOW}⚠️ 服务未响应，强制终止...${NC}"
        kill -9 $PID
        sleep 1
    fi
    
    if ! check_port_in_use $PORT true; then
        echo -e "${GREEN}✅ 服务已成功停止${NC}"
    else
        echo -e "${RED}❌ 服务停止失败${NC}"
    fi
}

# 函数：查看服务状态
check_status() {
    echo "============================================="
    echo "📊 服务状态检查"
    echo "============================================="
    
    local PID=$(get_port_pid $PORT)
    if [ -n "$PID" ]; then
        # 从日志文件中提取模型信息
        local model_path
        if [ -f "$LOG_FILE" ]; then
            model_path=$(grep -m 1 "model='" "$LOG_FILE" | sed "s/.*model='\([^']*\)'.*/\1/")
            if [ -n "$model_path" ]; then
                SELECTED_MODEL="$model_path"
            fi
        fi
        
        # 获取模型名称
        local model_name=$(basename "$SELECTED_MODEL")
        if [ -z "$model_name" ]; then
            model_name="未知模型"
        fi
        
        # 获取内存使用情况
        local mem_usage=$(ps -o rss= -p $PID | awk '{print $1/1024 "MB"}')
        
        # 获取运行时长
        local uptime=$(ps -o etime= -p $PID)
        
        # 获取GPU使用情况
        local gpu_info=$(nvidia-smi --query-gpu=utilization.gpu,memory.used --format=csv,noheader,nounits 2>/dev/null)
        if [ $? -eq 0 ]; then
            # 只取第一行数据，避免多GPU时的重复显示
            gpu_info=$(echo "$gpu_info" | head -n 1)
            gpu_usage=$(echo "$gpu_info" | awk -F',' '{print $1"%"}')
            gpu_mem=$(echo "$gpu_info" | awk -F',' '{print $2"MB"}')
        else
            gpu_usage="N/A"
            gpu_mem="N/A"
        fi
        
        # 获取主机名和IP地址
        local hostname=$(hostname)
        local ip_address=$(hostname -I | awk '{print $1}')
        
        echo -e "${GREEN}✅ 服务运行中${NC}"
        echo "🤖 模型信息:"
        echo "  ├─ 服务名称: $model_name"
        echo "  └─ 模型路径: $SELECTED_MODEL"
        echo ""
        echo "🌐 服务信息:"
        echo "  ├─ 主机名: $hostname"
        echo "  ├─ IP地址: $ip_address"
        echo "  ├─ 服务端口: $PORT"
        echo "  └─ API地址: http://$ip_address:$PORT"
        echo ""
        echo "📊 资源使用:"
        echo "  ├─ 进程ID: $PID"
        echo "  ├─ 内存使用: $mem_usage"
        echo "  ├─ GPU使用: $gpu_usage"
        echo "  └─ GPU显存: $gpu_mem"
        echo ""
        echo "🎯 日志文件: $LOG_FILE${NC}"
        echo "🎯 查看最新20行日志: tail -n 20 $LOG_FILE"
        echo "⏱️ 运行时长: $uptime"
        
        # 检查API是否可访问
        echo ""
        echo "🔍 API状态:"
        if curl -s "http://localhost:$PORT/health" > /dev/null; then
            echo -e "  └─ ${GREEN}服务正常${NC}"
            
            # 获取API版本信息
            local api_version=$(curl -s "http://localhost:$PORT/version" | grep -o '"version":"[^"]*"' | cut -d'"' -f4)
            if [ -n "$api_version" ]; then
                echo "    └─ API版本: $api_version"
            fi
        else
            echo -e "  └─ ${YELLOW}服务不可访问${NC}"
        fi
    else
        echo -e "${YELLOW}⚠️ 服务未运行 或 无权限查看服务状态！！${NC}"
        echo -e "${YELLOW}请使用nvitop或nvidia-smi查看GPU占用情况，检查是否有其他用户启动的服务在运行${NC}"
        # 尝试从日志文件中获取上次运行的模型
        if [ -f "$LOG_FILE" ]; then
            local last_model=$(grep -m 1 "model='" "$LOG_FILE" | sed "s/.*model='\([^']*\)'.*/\1/")
            if [ -n "$last_model" ]; then
                echo ""
                echo "📜 上次运行信息:"
                echo "  ├─ 模型名称: $(basename "$last_model")"
                echo "  └─ 模型路径: $last_model"
                SELECTED_MODEL="$last_model"
            fi
        fi
    fi
}

# 函数：查看日志
view_logs() {
    if [ -f "$LOG_FILE" ]; then
        echo "============================================="
        echo "📝 最新日志内容："
        echo "============================================="
        echo "日志文件: $LOG_FILE"
        echo "============================================="
        tail -n 20 "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️ 日志文件不存在: $LOG_FILE${NC}"
        echo -e "${YELLOW}请先启动服务以创建日志文件${NC}"
    fi
}

# 主循环
while true; do
    show_menu
    read -r opt
    echo ""
    case $opt in
        1) start_server ;;
        2) stop_server ;;
        3) check_status ;;
        4) view_logs ;;
        5) gpu_config ;;
        0) echo "👋 再见！"; exit 0 ;;
        *) echo -e "${RED}❌ 无效的选项${NC}" ;;
    esac
    echo ""
    echo -n "按回车键继续..."
    read -r
done 
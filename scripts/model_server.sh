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

# 设置vLLM引擎版本
export VLLM_USE_V1=${CONFIG_VLLM_ENGINE_VERSION:-0}

# ====== 初始化运行时变量（从配置或环境变量） ======
MODEL_ROOT="${MODEL_ROOT:-$CONFIG_MODEL_ROOT_DIR}"
PORT="${PORT:-$CONFIG_SERVER_PORT}"
DTYPE="${DTYPE:-$CONFIG_MODEL_DTYPE}"
LOG_FILE="${LOG_FILE:-$MODEL_ROOT/$CONFIG_SERVER_LOG_FILE}"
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

# 转换为绝对路径
MODEL_ROOT="$(cd "$(dirname "$MODEL_ROOT")" && pwd)/$(basename "$MODEL_ROOT")"
LOG_FILE="$(cd "$(dirname "$LOG_FILE")" && pwd)/$(basename "$LOG_FILE")"

# 使用命令行解析可用的 Python 解释器（在检查时确定）


# ====== 配置验证和修正 ======
# 如果启用了多GPU模式但GPU列表为空，自动禁用多GPU模式
if [ "$ENABLE_MULTI_GPU_INFERENCE" = "true" ] && [ -z "$GPU_INDICES" ]; then
    echo -e "${YELLOW}⚠️ 警告: 多GPU模式已启用，但GPU列表为空，自动禁用多GPU模式${NC}"
    ENABLE_MULTI_GPU_INFERENCE="false"
fi

# 如果禁用了多GPU模式，清空GPU列表并重置并行参数
if [ "$ENABLE_MULTI_GPU_INFERENCE" != "true" ]; then
    GPU_INDICES=""
    # 单GPU模式下，张量和管道并行度都应为1
    TENSOR_PARALLEL_SIZE=1
    PIPELINE_PARALLEL_SIZE=1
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
    fi
    
    # 管道并行
    echo -n "管道并行大小 (当前: $PIPELINE_PARALLEL_SIZE) [1-8]: "
    read -r pipeline_size
    if validate_parallel_size "$pipeline_size"; then
        PIPELINE_PARALLEL_SIZE=$pipeline_size
        echo -e "${GREEN}✅ 管道并行: $pipeline_size${NC}"
    else
        echo -e "${RED}⚠️ 保持原值${NC}"
    fi
    
    # GPU列表
    echo -n "GPU列表 (当前: ${GPU_INDICES:-自动}) [0,1,2,3]: "
    read -r gpu_indices
    if [ -z "$gpu_indices" ]; then
        GPU_INDICES=""
        ENABLE_MULTI_GPU_INFERENCE="false"
        echo -e "${GREEN}✅ 使用自动模式${NC}"
    elif validate_gpu_list "$gpu_indices"; then
        GPU_INDICES=$gpu_indices
        ENABLE_MULTI_GPU_INFERENCE="true"
        echo -e "${GREEN}✅ GPU列表: $gpu_indices${NC}"
    else
        echo -e "${RED}❌ 无效格式，保持原值${NC}"
    fi
}

# 函数：显示配置摘要
show_config_summary() {
    echo "╔════════════════════════════════════════════════════╗"
    echo "║           当前配置摘要                              ║"
    echo "╚════════════════════════════════════════════════════╝"
    
    # GPU选择模式
    if [ -n "$MANUAL_CUDA_IDX" ]; then
        echo "GPU选择: ${GREEN}手动指定 GPU $MANUAL_CUDA_IDX${NC}"
    else
        echo "GPU选择: ${YELLOW}自动选择${NC}"
    fi
    
    # 显存配置
    if [ -n "$CUSTOM_GPU_MEMORY_UTIL" ]; then
        echo "显存利用: ${GREEN}自定义 $CUSTOM_GPU_MEMORY_UTIL${NC}"
    elif [ "$LOW_MEMORY_MODE" = "true" ]; then
        echo "显存利用: ${YELLOW}低显存模式${NC}"
    else
        echo "显存利用: ${BLUE}高效模式 (0.95)${NC}"
    fi
    
    # 并行化配置
    echo "张量并行: ${CYAN}$TENSOR_PARALLEL_SIZE${NC}"
    echo "管道并行: ${CYAN}$PIPELINE_PARALLEL_SIZE${NC}"
    
    # 多GPU配置
    if [ "$ENABLE_MULTI_GPU_INFERENCE" = "true" ] && [ -n "$GPU_INDICES" ]; then
        echo "多GPU模式: ${GREEN}启用 ($GPU_INDICES)${NC}"
    else
        echo "多GPU模式: ${YELLOW}禁用${NC}"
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
                        echo -n "输入GPU索引: "
                        read -r idx
                        if validate_gpu_idx "$idx"; then
                            MANUAL_CUDA_IDX=$idx
                            echo -e "${GREEN}✅ 已设置 GPU $idx${NC}"
                        else
                            echo -e "${RED}❌ 无效索引${NC}"
                        fi
                        ;;
                    2)
                        MANUAL_CUDA_IDX=""
                        echo -e "${GREEN}✅ 已设置自动选择${NC}"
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
                        else
                            echo -e "${RED}❌ 无效值${NC}"
                        fi
                        ;;
                    2)
                        CUSTOM_GPU_MEMORY_UTIL=""
                        echo -e "${GREEN}✅ 已重置为默认${NC}"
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
                else
                    LOW_MEMORY_MODE="true"
                    echo -e "${GREEN}✅ 已启用低显存模式${NC}"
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
    
    # 选择GPU
    if [ -n "$MANUAL_CUDA_IDX" ]; then
        CUDA_IDX="$MANUAL_CUDA_IDX"
        echo "🎮 使用手动指定的GPU: $CUDA_IDX"
    else
        CUDA_IDX=$(get_best_cuda_idx)
        echo "🚀 自动选择空闲显存最大的GPU: $CUDA_IDX"
    fi
    
    export CUDA_VISIBLE_DEVICES=$CUDA_IDX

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
    local MAX_MODEL_LEN="23056"   # 默认最大序列长度
    
    # 显存使用率优先级: 自定义 > 低利用率模式 > 默认90%
    if [ -n "$CUSTOM_GPU_MEMORY_UTIL" ]; then
        GPU_MEMORY_UTIL="$CUSTOM_GPU_MEMORY_UTIL"
        echo "🔧 显存配置: 使用自定义显存使用率 ${GPU_MEMORY_UTIL} (${CUSTOM_GPU_MEMORY_UTIL})"
    elif [ "$LOW_MEMORY_MODE" = "true" ]; then
        # 低利用率模式：根据模型名称调整参数
        if [[ "$MODEL_NAME" == *"1.7B"* || "$MODEL_NAME" == *"1.8B"* ]]; then
            GPU_MEMORY_UTIL="0.4"  # 小模型使用40%显存
            MAX_MODEL_LEN="40960"
        elif [[ "$MODEL_NAME" == *"2.8B"* || "$MODEL_NAME" == *"3B"* ]]; then
            GPU_MEMORY_UTIL="0.5"  # 中等模型使用50%显存
            MAX_MODEL_LEN="40960"
        elif [[ "$MODEL_NAME" == *"7B"* || "$MODEL_NAME" == *"8B"* ]]; then
            GPU_MEMORY_UTIL="0.7"  # 大模型使用70%显存
            MAX_MODEL_LEN="40960"
        else
            GPU_MEMORY_UTIL="0.6"  # 未知模型使用60%显存
            MAX_MODEL_LEN="40960"
        fi
        echo "🔧 显存配置: 低利用率模式 - 根据模型大小自动设置 ${GPU_MEMORY_UTIL} (${MODEL_NAME})"
    else
        # 默认使用95%显存利用率
        GPU_MEMORY_UTIL="0.95"
        echo "🔧 显存配置: 使用默认高效模式 ${GPU_MEMORY_UTIL} (95%)"
    fi
    
    EXTRA_ARGS="$EXTRA_ARGS --max-model-len $MAX_MODEL_LEN"
    echo "📏 最大序列长度: $MAX_MODEL_LEN"
    
    # 设置分布式推理配置
    if [ "$ENABLE_MULTI_GPU_INFERENCE" = "true" ] && [ -n "$GPU_INDICES" ]; then
        export CUDA_VISIBLE_DEVICES="$GPU_INDICES"
        echo ""
        echo "📦 分布式推理配置:"
        echo "  ✅ 多GPU推理模式: 已启用"
        echo "  📊 张量并行大小: $TENSOR_PARALLEL_SIZE"
        echo "  📊 管道并行大小: $PIPELINE_PARALLEL_SIZE"
        echo "  🎮 使用GPU列表: $GPU_INDICES"
    else
        export CUDA_VISIBLE_DEVICES=$CUDA_IDX
        echo ""
        echo "📦 推理配置:"
        echo "  ✅ 单GPU推理模式"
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
        --tensor-parallel-size $TENSOR_PARALLEL_SIZE \
        --pipeline-parallel-size $PIPELINE_PARALLEL_SIZE \
        --gpu-memory-utilization $GPU_MEMORY_UTIL \
        --enable-auto-tool-choice \
        --tool-call-parser hermes \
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
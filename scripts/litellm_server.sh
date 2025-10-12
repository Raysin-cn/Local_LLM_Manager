#!/bin/bash

# =============================================
# LiteLLM 代理服务管理脚本
# =============================================

# 加载环境变量
if [ -f "$(dirname "$0")/../.env" ]; then
    source "$(dirname "$0")/../.env"
else
    echo -e "\033[0;31m❌ 错误: .env 文件不存在\033[0m"
    exit 1
fi

# 配置参数
MODEL_ROOT="${MODEL_ROOT:-$(pwd)}"
LITELLM_PORT="${LITELLM_PORT:-4000}"
LITELLM_CONFIG_PATH="${LITELLM_CONFIG_PATH:-./configs/litellm_config.yaml}"
LOG_FILE="${LOG_FILE:-./litellm_service.log}"
SELECTED_MODEL=""

# 转换为绝对路径
MODEL_ROOT="$(cd "$(dirname "$MODEL_ROOT")" && pwd)/$(basename "$MODEL_ROOT")"
LOG_FILE="$(cd "$(dirname "$LOG_FILE")" && pwd)/$(basename "$LOG_FILE")"
CONFIG_PATH="$(cd "$(dirname "$LITELLM_CONFIG_PATH")" && pwd)/$(basename "$LITELLM_CONFIG_PATH")"

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# 函数：检测端口是否被占用
check_port_in_use() {
    local port=$1
    local silent=${2:-false}

    if ss -tuln 2>/dev/null | grep -q ":$port "; then
        [ "$silent" = false ] && echo -e "${YELLOW}检测到端口 $port 被占用${NC}"
        return 0
    fi

    return 1
}

# 函数：获取占用指定端口的进程ID
get_port_pid() {
    local port=$1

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
    echo "🚀 LiteLLM 代理服务管理"
    echo "============================================="
    echo "1. 启动 LiteLLM 代理服务"
    echo "2. 停止 LiteLLM 代理服务"
    echo "3. 查看服务状态"
    echo "4. 查看服务日志"
    echo "5. 测试代理服务"
    echo "6. 编辑配置文件"
    echo "0. 返回上一级"
    echo "============================================="
    echo -n "请选择操作 [0-6]: "
}

# 函数：检查Python解释器和LiteLLM
check_python_and_litellm() {
    # 解析可用 Python 命令
    if command -v python >/dev/null 2>&1; then
        PY_CMD="python"
    elif command -v python3 >/dev/null 2>&1; then
        PY_CMD="python3"
    else
        echo -e "${RED}❌ 错误: 未找到可用的 Python 解释器${NC}"
        return 1
    fi

    # 检查 LiteLLM 是否安装
    if ! "$PY_CMD" -c "import litellm" 2>/dev/null; then
        echo -e "${RED}❌ 错误: LiteLLM未安装${NC}"
        echo -e "${YELLOW}请先安装: pip install 'litellm[proxy]'${NC}"
        return 1
    fi

    return 0
}

# 函数：列出可用模型
list_models() {
    echo "============================================="
    echo "📚 可用模型列表："
    echo "============================================="

    echo "模型根目录: $MODEL_ROOT"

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
    echo -n "请选择要配置的模型 [1-$((i-1))]: "

    read -r choice

    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -lt "$i" ]; then
        SELECTED_MODEL="${models[$choice]}"
    else
        SELECTED_MODEL=""
    fi
}

# 函数：生成动态配置文件
generate_config() {
    local model_path="$1"
    local model_name=$(basename "$model_path")

    cat > "$CONFIG_PATH" << EOF
model_list:
  - model_name: ${model_name}
    litellm_params:
      model: huggingface/${model_name}
      api_base: http://localhost:8000
      model_path: ${model_path}

litellm_settings:
  set_verbose: true
  drop_params: true

general_settings:
  master_key: sk-1234
EOF

    echo -e "${GREEN}✅ 已生成配置文件: $CONFIG_PATH${NC}"
}

# 函数：启动LiteLLM服务
start_litellm_server() {
    # 检查Python环境和LiteLLM
    if ! check_python_and_litellm; then
        return 1
    fi

    # 检查端口占用
    if check_port_in_use $LITELLM_PORT; then
        echo -e "${RED}❌ 错误: 端口 $LITELLM_PORT 已被占用${NC}"
        return 1
    fi

    # 选择模型
    list_models

    if [ -z "$SELECTED_MODEL" ] || [ ! -d "$SELECTED_MODEL" ]; then
        echo -e "${RED}❌ 错误: 未选择有效的模型${NC}"
        return 1
    fi

    # 生成动态配置
    generate_config "$SELECTED_MODEL"

    # 检查配置文件
    if [ ! -f "$CONFIG_PATH" ]; then
        echo -e "${RED}❌ 错误: 配置文件不存在: $CONFIG_PATH${NC}"
        return 1
    fi

    local MODEL_NAME=$(basename "$SELECTED_MODEL")

    # 启动服务前，删除旧日志文件
    if [ -f "$LOG_FILE" ]; then
        rm -f "$LOG_FILE"
    fi

    echo -e "${YELLOW}⏳ 正在启动 LiteLLM 代理服务...${NC}"
    echo "🤖 使用Python: $PY_CMD"
    echo "📂 模型名称: $MODEL_NAME"
    echo "📁 模型路径: $SELECTED_MODEL"
    echo "🔌 服务端口: $LITELLM_PORT"
    echo "⚙️ 配置文件: $CONFIG_PATH"

    # 启动LiteLLM代理服务
    OLD_UMASK=$(umask)
    umask 000
    "$PY_CMD" -m litellm --config "$CONFIG_PATH" --port "$LITELLM_PORT" > "$LOG_FILE" 2>&1 &
    umask "$OLD_UMASK"

    sleep 5

    if check_port_in_use $LITELLM_PORT true; then
        echo -e "${GREEN}✅ LiteLLM 代理服务启动成功！${NC}"
        echo "🤖 模型名称: $MODEL_NAME"
        echo "🌐 服务地址: http://localhost:$LITELLM_PORT"
        echo "🎯 日志文件: $LOG_FILE"
        echo "🔑 API Key: sk-1234"
        echo "📖 API文档: http://localhost:$LITELLM_PORT/docs"
    else
        echo -e "${YELLOW}⚠️ 服务启动失败，请检查日志文件: $LOG_FILE${NC}"
    fi
}

# 函数：停止服务
stop_litellm_server() {
    local PID=$(get_port_pid $LITELLM_PORT)

    if [ -z "$PID" ]; then
        echo -e "${YELLOW}⚠️ 未发现运行中的 LiteLLM 服务${NC}"
        return 0
    fi

    echo -e "${YELLOW}⏳ 正在停止 LiteLLM 服务 (PID: $PID)...${NC}"

    kill $PID
    sleep 2

    if kill -0 $PID 2>/dev/null; then
        echo -e "${YELLOW}⚠️ 服务未响应，强制终止...${NC}"
        kill -9 $PID
        sleep 1
    fi

    if ! check_port_in_use $LITELLM_PORT true; then
        echo -e "${GREEN}✅ LiteLLM 服务已成功停止${NC}"
    else
        echo -e "${RED}❌ LiteLLM 服务停止失败${NC}"
    fi
}

# 函数：查看服务状态
check_litellm_status() {
    echo "============================================="
    echo "📊 LiteLLM 服务状态检查"
    echo "============================================="

    local PID=$(get_port_pid $LITELLM_PORT)
    if [ -n "$PID" ]; then
        local mem_usage=$(ps -o rss= -p $PID | awk '{print $1/1024 "MB"}')
        local uptime=$(ps -o etime= -p $PID)
        local hostname=$(hostname)
        local ip_address=$(hostname -I | awk '{print $1}')

        echo -e "${GREEN}✅ LiteLLM 服务运行中${NC}"
        echo "🌐 服务信息:"
        echo "  ├─ 主机名: $hostname"
        echo "  ├─ IP地址: $ip_address"
        echo "  ├─ 服务端口: $LITELLM_PORT"
        echo "  └─ API地址: http://$ip_address:$LITELLM_PORT"
        echo ""
        echo "📊 资源使用:"
        echo "  ├─ 进程ID: $PID"
        echo "  ├─ 内存使用: $mem_usage"
        echo "  └─ 运行时长: $uptime"
        echo ""
        echo "🎯 日志文件: $LOG_FILE"
        echo "📖 API文档: http://localhost:$LITELLM_PORT/docs"

        # 检查API状态
        echo ""
        echo "🔍 API状态:"
        if curl -s "http://localhost:$LITELLM_PORT/health" > /dev/null; then
            echo -e "  └─ ${GREEN}服务正常${NC}"
        else
            echo -e "  └─ ${YELLOW}服务不可访问${NC}"
        fi
    else
        echo -e "${YELLOW}⚠️ LiteLLM 服务未运行${NC}"
    fi
}

# 函数：查看日志
view_litellm_logs() {
    if [ -f "$LOG_FILE" ]; then
        echo "============================================="
        echo "📝 LiteLLM 最新日志内容："
        echo "============================================="
        echo "日志文件: $LOG_FILE"
        echo "============================================="
        tail -n 20 "$LOG_FILE"
    else
        echo -e "${YELLOW}⚠️ 日志文件不存在: $LOG_FILE${NC}"
    fi
}

# 函数：测试代理服务
test_litellm_service() {
    echo "============================================="
    echo "🧪 测试 LiteLLM 代理服务"
    echo "============================================="

    if ! check_port_in_use $LITELLM_PORT true; then
        echo -e "${RED}❌ LiteLLM 服务未运行${NC}"
        return 1
    fi

    echo "正在测试 API 连接..."

    # 测试健康检查
    if curl -s "http://localhost:$LITELLM_PORT/health" > /dev/null; then
        echo -e "${GREEN}✅ 健康检查通过${NC}"
    else
        echo -e "${RED}❌ 健康检查失败${NC}"
        return 1
    fi

    # 测试模型列表
    echo "获取模型列表..."
    curl -s "http://localhost:$LITELLM_PORT/v1/models" | python3 -m json.tool 2>/dev/null || echo "获取模型列表失败"

    echo ""
    echo "🎯 可以使用以下命令测试 chat completions:"
    echo "curl -X POST http://localhost:$LITELLM_PORT/v1/chat/completions \\"
    echo "  -H \"Content-Type: application/json\" \\"
    echo "  -H \"Authorization: Bearer sk-1234\" \\"
    echo "  -d '{\"model\": \"local-model\", \"messages\": [{\"role\": \"user\", \"content\": \"Hello!\"}]}'"
}

# 函数：编辑配置文件
edit_config() {
    echo "============================================="
    echo "⚙️ 编辑 LiteLLM 配置文件"
    echo "============================================="
    echo "配置文件路径: $CONFIG_PATH"
    echo ""

    if [ -f "$CONFIG_PATH" ]; then
        echo "当前配置内容:"
        echo "============================================="
        cat "$CONFIG_PATH"
        echo "============================================="
        echo ""
        echo "请使用您喜欢的编辑器编辑配置文件："
        echo "vim $CONFIG_PATH"
        echo "nano $CONFIG_PATH"
    else
        echo -e "${YELLOW}⚠️ 配置文件不存在，将在下次启动服务时自动生成${NC}"
    fi
}

# 主循环
while true; do
    show_menu
    read -r opt
    echo ""
    case $opt in
        1) start_litellm_server ;;
        2) stop_litellm_server ;;
        3) check_litellm_status ;;
        4) view_litellm_logs ;;
        5) test_litellm_service ;;
        6) edit_config ;;
        0) echo "👋 再见！"; exit 0 ;;
        *) echo -e "${RED}❌ 无效的选项${NC}" ;;
    esac
    echo ""
    echo -n "按回车键继续..."
    read -r
done
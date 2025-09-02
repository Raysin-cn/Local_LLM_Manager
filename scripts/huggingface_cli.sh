#!/bin/bash

# =============================================
# Hugging Face 模型下载工具
# =============================================

# 加载环境变量
if [ -f "$(dirname "$0")/../.env" ]; then
    source "$(dirname "$0")/../.env"
else
    echo -e "\033[0;31m❌ 错误: .env 文件不存在\033[0m"
    exit 1
fi

# 配置参数
MODEL_ROOT="${MODEL_ROOT:-$(pwd)}"     # 模型根目录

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
    if ! "$PY_CMD" -c "import huggingface_hub" 2>/dev/null; then
        echo -e "${RED}❌ 错误: huggingface_hub包未安装，请先安装必要的依赖 (例如: $PY_CMD -m pip install huggingface_hub)${NC}"
        return 1
    fi

    return 0
}

# 使用当前激活的Python环境
if ! check_python; then
    exit 1
fi

echo -e "\033[0;32m✅ 使用当前环境的Python解释器: $PY_CMD\033[0m"

# 使用当前环境的huggingface-cli
# 优先使用 huggingface-cli 命令，如果不存在则使用 Python 模块方式
if command -v huggingface-cli >/dev/null 2>&1; then
    HF_CLI_PATH="huggingface-cli"
    echo -e "\033[0;32m✅ 使用 huggingface-cli 命令\033[0m"
else
    HF_CLI_PATH="$PY_CMD -m huggingface_hub.commands.huggingface_cli"
    echo -e "\033[0;32m✅ 使用 Python 模块方式: $HF_CLI_PATH\033[0m"
fi
# HF_ENDPOINT="${HF_ENDPOINT:-https://hf-mirror.com}"
# HF_ENDPOINT="https://huggingface.co"
HF_ENDPOINT="https://hf-mirror.com"
HF_TOKEN="$HF_TOKEN"

# 设置代理
if [ -n "$HTTP_PROXY" ]; then
    export http_proxy="$HTTP_PROXY"
    export https_proxy="$HTTP_PROXY"
    echo -e "${YELLOW}使用代理: $HTTP_PROXY${NC}"
fi

# 禁用SSL验证
export CURL_CA_BUNDLE=""
export REQUESTS_CA_BUNDLE=""

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# 函数：检查网络连接
check_network() {
    echo -e "${YELLOW}正在检查网络连接...${NC}"
    if [ -n "$HTTP_PROXY" ]; then
        echo -e "${YELLOW}使用代理进行网络检查...${NC}"
        if curl -x "$HTTP_PROXY" -s "$HF_ENDPOINT" > /dev/null; then
            echo -e "${GREEN}网络连接正常${NC}"
            return 0
        else
            echo -e "${RED}网络连接失败，请检查代理设置${NC}"
            return 1
        fi
    else
        # 提取域名用于 ping
        host=$(echo "$HF_ENDPOINT" | sed -E 's#^https?://##' | cut -d/ -f1)
        if ping -c 1 "$host" > /dev/null 2>&1; then
            echo -e "${GREEN}网络连接正常${NC}"
            return 0
        else
            echo -e "${RED}网络连接失败，请检查网络设置${NC}"
            return 1
        fi
    fi
}

# 函数：检查环境
check_env() {
    # 使用 command -v 来检查 Python 命令是否可用，而不是 -x 测试
    if ! command -v "$PY_CMD" >/dev/null 2>&1; then
        echo -e "${RED}❌ 错误: Python解释器不存在或不可执行: $PY_CMD${NC}"
        return 1
    fi
    
    # 检查 huggingface-cli 是否可用
    if [[ "$HF_CLI_PATH" == *"python"* ]]; then
        # 如果是 Python 模块方式，检查模块是否可用
        if ! "$PY_CMD" -c "import huggingface_hub.commands.huggingface_cli" 2>/dev/null; then
            echo -e "${RED}❌ 错误: huggingface_hub.commands.huggingface_cli模块不可用${NC}"
            return 1
        fi
    else
        # 如果是命令行方式，使用 command -v 检查命令是否可用
        if ! command -v "$HF_CLI_PATH" >/dev/null 2>&1; then
            echo -e "${RED}❌ 错误: huggingface-cli不存在或不可执行: $HF_CLI_PATH${NC}"
            return 1
        fi
    fi
    
    return 0
}

# 检查环境和网络
if ! check_env || ! check_network; then
    exit 1
fi

# 显示菜单
echo "============================================="
echo "🤖 Hugging Face 模型下载工具"
echo "============================================="
echo "1. 下载 ChatGLM3-6B"
echo "2. 下载 DeepSeek-V3-0324"
echo "3. 下载 Qwen2.5-VL-7B-Instruct"
echo "4. 自定义下载"
echo "0. 返回上一级"
echo "============================================="
echo -n "请选择要下载的模型 [0-4]: "

read -r choice
echo ""

case $choice in
    1)
        echo -e "${YELLOW}⏳ 正在下载 ChatGLM3-6B...${NC}"
        model_id="THUDM/chatglm3-6b"
        model_name="chatglm3-6b"
        model_dir="$MODEL_ROOT/$model_name"
        mkdir -p "$model_dir"
        HF_ENDPOINT="$HF_ENDPOINT" "$HF_CLI_PATH" download "$model_id" --local-dir "$model_dir" --local-dir-use-symlinks False
        ;;
    2)
        echo -e "${YELLOW}⏳ 正在下载 DeepSeek-V3-0324...${NC}"
        model_id="deepseek-ai/DeepSeek-V3-0324"
        model_name="DeepSeek-V3-0324"
        model_dir="$MODEL_ROOT/$model_name"
        mkdir -p "$model_dir"
        HF_ENDPOINT="$HF_ENDPOINT" "$HF_CLI_PATH" download "$model_id" --local-dir "$model_dir" --local-dir-use-symlinks False
        ;;
    3)
        echo -e "${YELLOW}⏳ 正在下载 Qwen2.5-VL-7B-Instruct...${NC}"
        model_id="Qwen/Qwen2.5-VL-7B-Instruct"
        model_name="Qwen2.5-VL-7B-Instruct"
        model_dir="$MODEL_ROOT/$model_name"
        mkdir -p "$model_dir"
        HF_ENDPOINT="$HF_ENDPOINT" "$HF_CLI_PATH" download "$model_id" --local-dir "$model_dir" --local-dir-use-symlinks False
        ;;
    4)
        echo "请输入模型ID（例如：THUDM/chatglm3-6b）："
        read -r model_id
        
        # 从模型ID中提取模型名
        model_name=$(echo "$model_id" | cut -d'/' -f2)
        if [ -z "$model_name" ]; then
            echo -e "${RED}❌ 无效的模型ID格式，请使用 组织名/模型名 的格式${NC}"
            exit 1
        fi
        
        # 设置保存路径
        model_dir="$MODEL_ROOT/$model_name"
        echo -e "模型将保存到: $model_dir"
        
        echo -e "${YELLOW}⏳ 正在下载 $model_id...${NC}"
        mkdir -p "$model_dir"
        HF_ENDPOINT="$HF_ENDPOINT" "$HF_CLI_PATH" download "$model_id" --local-dir "$model_dir" --local-dir-use-symlinks False
        ;;
    0)
        echo "👋 返回上一级"
        exit 0
        ;;
    *)
        echo -e "${RED}❌ 无效的选项${NC}"
        exit 1
        ;;
esac

# 检查下载结果
if [ $? -eq 0 ]; then
    echo -e "${GREEN}✅ 下载完成！${NC}"
    echo "模型已保存到: $model_dir"
else
    echo -e "${RED}❌ 下载失败，请检查错误信息${NC}"
fi
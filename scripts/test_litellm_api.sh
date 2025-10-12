#!/bin/bash

# =============================================
# LiteLLM API 测试脚本
# =============================================

# 加载环境变量
if [ -f "$(dirname "$0")/../.env" ]; then
    source "$(dirname "$0")/../.env"
else
    echo -e "\033[0;31m❌ 错误: .env 文件不存在\033[0m"
    exit 1
fi

LITELLM_PORT="${LITELLM_PORT:-4000}"

# 颜色定义
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo "============================================="
echo "🧪 LiteLLM API 测试"
echo "============================================="

# 检查服务是否运行
if ! ss -tuln 2>/dev/null | grep -q ":$LITELLM_PORT "; then
    echo -e "${RED}❌ LiteLLM 服务未运行在端口 $LITELLM_PORT${NC}"
    exit 1
fi

# 测试健康检查
echo "1. 测试健康检查..."
if curl -s "http://localhost:$LITELLM_PORT/health" > /dev/null; then
    echo -e "${GREEN}✅ 健康检查通过${NC}"
else
    echo -e "${RED}❌ 健康检查失败${NC}"
    exit 1
fi

# 测试模型列表
echo ""
echo "2. 获取模型列表..."
models_response=$(curl -s "http://localhost:$LITELLM_PORT/v1/models")
if [ $? -eq 0 ]; then
    echo -e "${GREEN}✅ 模型列表获取成功${NC}"
    echo "$models_response" | python3 -m json.tool 2>/dev/null || echo "$models_response"
else
    echo -e "${RED}❌ 模型列表获取失败${NC}"
fi

# 测试 Chat Completions
echo ""
echo "3. 测试 Chat Completions..."
chat_response=$(curl -s -X POST "http://localhost:$LITELLM_PORT/v1/chat/completions" \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer sk-1234" \
    -d '{
        "model": "local-model",
        "messages": [
            {"role": "user", "content": "Hello! Please respond briefly."}
        ],
        "max_tokens": 50
    }')

if [ $? -eq 0 ]; then
    echo -e "${GREEN}✅ Chat Completions 测试成功${NC}"
    echo "$chat_response" | python3 -m json.tool 2>/dev/null || echo "$chat_response"
else
    echo -e "${RED}❌ Chat Completions 测试失败${NC}"
fi

echo ""
echo "============================================="
echo "🎯 测试完成"
echo "============================================="
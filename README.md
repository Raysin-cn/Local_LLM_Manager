# 本地大语言模型管理系统

一个用于管理本地大语言模型的综合工具，支持模型下载、服务部署和状态监控。

## 功能特点

- 🚀 模型下载：支持从 Hugging Face 下载各种大语言模型
- 🔌 服务部署：一键启动/停止模型服务
- 📊 状态监控：实时查看服务状态和资源使用情况
- 🛠️ 配置灵活：通过环境变量轻松配置各项参数
- 🎨 交互友好：彩色终端界面，操作简单直观


## Tips:
- FP8兼容性问题：目前A100不支持FP8。


## 快速开始

1. 克隆项目：
```bash
git clone <repository-url>
cd <project-directory>
```

2. 使用conda构建vllm Python虚拟环境：
```bash
# 创建Python 3.10的conda环境
conda create -n vllm python=3.10 -y

# 激活环境
conda activate vllm

# 安装必要的依赖包
pip install vllm huggingface-hub

# 验证安装
python -c "import vllm; print('vllm安装成功')"
```

3. 配置环境：
```bash
# 复制示例配置文件
cp .env.template .env

# 编辑配置文件
vim .env
```

4. 运行管理工具：
```bash
./llm_manager.sh
```

## 配置文件说明

`.env` 文件包含以下主要配置项：

```ini
# 模型配置
MODEL_ROOT=/home/models  # 模型存储根目录
PORT=12345              # 服务端口
DTYPE=float16          # 模型精度

# 日志配置
LOG_FILE=/home/models/llm_service.log  # 日志文件路径

# 服务配置
TENSOR_PARALLEL_SIZE=1
MAX_MODEL_LEN=4096
MAX_BATCH_SIZE=32
MAX_NUM_BATCHED_TOKENS=4096
```

**注意：** 不再需要配置 `PYTHON_PATH`，脚本会自动使用当前激活的conda环境中的Python解释器。

## 使用说明

### 环境准备

**重要：** 在运行任何脚本之前，请确保已激活正确的conda环境：

```bash
# 激活vllm环境
conda activate vllm

# 验证环境
python -c "import vllm; print('vllm环境就绪')"
```

#### 运行前检查是否已有LLM服务在运行
```bash
# 查看GPU进程与显存占用（定位已运行的推理服务）
nvidia-smi

# 使用 nvitop（若已安装）更直观地查看进程与显存
nvitop
```
- 在启动新的服务前，建议先查看当前机器是否已经有LLM服务在运行；若已有可用服务，可直接复用，避免重复占用显存。
- 若确认已有合适的服务在运行，可直接使用现有服务的接口地址与端口进行连接与测试。





### 主菜单功能

1. 模型下载管理
   - 支持预置模型快速下载
   - 支持自定义模型下载
   - 自动处理模型依赖

2. 模型服务管理
   - 启动/停止模型服务
   - 查看服务状态
   - 查看服务日志

3. 系统状态检查
   - Python 环境检查
   - 模型目录状态
   - GPU 资源监控

### 常用命令

#### 手动激活环境后运行（推荐用于开发调试）
```bash
# 激活conda环境（必须）
conda activate vllm

# 启动管理工具
./llm_manager.sh

# 直接启动模型服务
./scripts/model_server.sh

# 直接下载模型
./scripts/huggingface_cli.sh
```

## 目录结构

### 项目目录结构
```
.
├── .env                                    # 环境配置文件
├── llm_manager.sh                          # 主管理脚本
├── start_with_env.sh                       # 自动激活环境的主管理脚本
├── check_environment.sh                    # 环境检查脚本
├── scripts/                                # 功能脚本目录
│   ├── huggingface_cli.sh                  # 模型下载脚本
│   ├── model_server.sh                     # 服务管理脚本
│   └── test_api.sh                         # API测试脚本
└── README.md                               # 项目说明文档
```

### 模型目录结构
```
MODEL_ROOT/                 # 模型根目录（由 MODEL_ROOT 环境变量指定）
├── chatglm3-6b/           # ChatGLM3-6B 模型目录
│   ├── config.json        # 模型配置文件
│   ├── model.safetensors  # 模型权重文件
│   └── tokenizer.json     # 分词器文件
├── Qwen1.5-7B-Chat/       # Qwen1.5-7B-Chat 模型目录
│   ├── config.json
│   ├── model.safetensors
│   └── tokenizer.json
└── Qwen2.5-VL-7B-Instruct/ # Qwen2.5-VL-7B-Instruct 模型目录
    ├── config.json
    ├── model.safetensors
    └── tokenizer.json
```

## 注意事项

1. 首次使用前请确保：
   - 已安装并配置好conda环境
   - 已激活vllm conda环境（`conda activate vllm`）
   - 已安装必要的 Python 包（vllm, huggingface-hub）
   - 有足够的磁盘空间
   - GPU 驱动正确安装

2. 服务启动可能需要较长时间，请耐心等待

3. 如果遇到问题：
   - 确保已激活正确的conda环境
   - 检查日志文件
   - 确认环境配置
   - 确保端口未被占用

4. **环境管理提示：**
   - 每次打开新的终端都需要重新激活conda环境
   - 可以使用 `conda init` 配置自动激活
   - 建议使用项目提供的自动环境激活脚本

## 环境管理最佳实践

### 1. 创建专用环境
```bash
# 创建Python 3.10的专用环境
conda create -n vllm python=3.10 -y

# 激活环境
conda activate vllm

# 安装依赖
pip install vllm huggingface-hub
```

### 2. 环境持久化
```bash
# 配置conda自动激活（可选）
conda init zsh  # 或 conda init bash

# 或者创建别名
echo 'alias vllm-env="conda activate vllm"' >> ~/.zshrc
source ~/.zshrc
```

### 3. 使用自动激活脚本
项目提供了多个自动激活环境的脚本，推荐日常使用：
- `./start_with_env.sh` - 启动主管理工具
- `./scripts/start_server_with_env.sh` - 启动模型服务
- `./scripts/download_model_with_env.sh` - 下载模型

### 4. 环境验证
```bash
# 检查当前环境
conda info --envs

# 验证vllm安装
python -c "import vllm; print('vllm版本:', vllm.__version__)"

# 检查Python路径
which python

# 使用项目提供的环境检查脚本
./check_environment.sh
```

## 常见问题

1. Q: 如何修改服务端口？
   A: 在 `.env` 文件中修改 `PORT` 参数

2. Q: 如何更改模型存储位置？
   A: 在 `.env` 文件中修改 `MODEL_ROOT` 参数

3. Q: 服务启动失败怎么办？
   A: 检查日志文件，确认端口是否被占用，模型是否正确下载

4. Q: 提示"未找到Python解释器"或"vllm包未安装"？
   A: 确保已激活vllm conda环境：`conda activate vllm`

5. Q: 如何检查当前Python环境？
   A: 运行 `which python` 和 `python -c "import vllm"` 来验证

6. Q: 每次都要手动激活环境很麻烦？
   A: 可以在项目目录下创建启动脚本，自动激活环境后运行相应命令

## 贡献指南

欢迎提交 Issue 和 Pull Request 来帮助改进项目。

## 许可证

[MIT License](LICENSE)

#!/bin/bash
# 李广龙
# 脚本说明: 部署 Python 项目
# 主目录只保留一个 .py 作为入口，其他 py 放到子文件夹；镜像名=入口文件名(无.py)
# 在入口文件同目录新建data文件夹，该文件夹会挂载到docker镜像内
INSTRUCTIONS="部署 Python 项目(入口=当前目录唯一.py)"
# author: 李广龙
# email: nuo010@126.com
version=v3.4
#################################################################
# 更新计划
# Python 基础镜像（仅当自动生成 Dockerfile 时使用）
PYTHON_IMAGE=python:3.12-slim
#=======================================
# 后台 Python 部署 ======================
# python 解释器，空则用 python3
PYTHON_PATH=""
# 主入口脚本（空则自动取当前目录唯一的 .py）
APP_ENTRY=""
#======================================

# 或者执行脚本时添加 devops 参数即可
AUTOMATIC=false
#AUTOMATIC=true

# 自动部署方式
DEVOPSMODE=docker
#################################################################
# 备份目录 back/ 下保留的备份数量（按时间戳目录）
ReservedBackupNum=10
# docker 镜像保留数量
ReservedDockerImagesNum=5
#################################################################
# 项目名/镜像名（空则=入口.py 去掉扩展名，由脚本自动检测）
SERVICE_NAME=""
# 主入口脚本路径（相对 bootpath，空则自动检测）
SERVICE_PATH=""
SERVER_ALL_PATH=""
# 挂载目录
DATA_PATH=data
LOG_PATH=logs
BACK_PATH=back


IP=$(ifconfig -a | grep inet | grep -v 127.0.0.1 | grep -v inet6 | awk '{print $2}' | tr -d "addrs" | tr '\n' ';')
# 当前时间
DATEVERSION=$(date +'%Y%m%d%H%M')
# 获取当前 sh 所在目录的绝对路径（兼容 Linux/macOS）
bootpath=$(cd "$(dirname "$0")" && pwd)
logspath=$bootpath/$LOG_PATH
datapath=$bootpath/$DATA_PATH
backpath=$bootpath/$BACK_PATH

# 颜色定义（需在 detect_py_entry 前）
RED='\e[1;31m'
GREEN='\e[1;32m'
YELLOW='\033[1;33m'
BLUE='\E[1;34m'
PINK='\E[1;35m'
RES='\033[0m'

# 当前目录有且仅有一个 .py 时：作为入口，其名(无.py)作为 SERVICE_NAME/镜像名
detect_py_entry() {
  local count=0
  local found=""
  for f in "$bootpath"/*.py; do
    [ -f "$f" ] || continue
    count=$((count + 1))
    found=$f
  done
  if [ "$count" -ne 1 ]; then
    echo -e "${RED}当前目录须有且仅有 1 个 .py 文件作为入口，当前有 ${count} 个，退出!${RES}" >&2
    exit 1
  fi
  APP_ENTRY=$(basename "$found")
  SERVICE_NAME="${APP_ENTRY%.py}"
}
if [ -z "$APP_ENTRY" ]; then
  detect_py_entry
fi
if [ -z "$PYTHON_PATH" ]; then
  PYTHON_PATH="python3"
fi
if [ -z "$SERVICE_PATH" ]; then
  SERVICE_PATH=$APP_ENTRY
fi
if [ -z "$SERVICE_NAME" ]; then
  SERVICE_NAME="${APP_ENTRY%.py}"
fi
SERVER_ALL_PATH="${bootpath}/${SERVICE_PATH}"

# touch Dockerfile
createDockerfile() {
  # 镜像名/入口由变量决定：当前目录唯一 .py 作为入口，其名为 SERVICE_NAME
  cat >./Dockerfile <<DOCKERFILE_EOF
FROM ${PYTHON_IMAGE}
ENV PYTHONUNBUFFERED=1 \
    TZ=Asia/Shanghai \
    DEBIAN_FRONTEND=noninteractive
RUN apt-get update && \
    apt-get install -y --no-install-recommends tzdata && \
    ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && \
    echo $TZ > /etc/timezone && \
    rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt .
RUN pip install --root-user-action=ignore --no-cache-dir -r requirements.txt
COPY . .
CMD ["python", "${APP_ENTRY}"]
DOCKERFILE_EOF
}

createDockerIgnore() {
  cat >./.dockerignore <<EOF
data
logs
back
*.pyc
__pycache__
.git
Dockerfile
.dockerignore
deploy.sh
EOF
}
createConfLogs() {
  for dir in "$DATA_PATH" "$LOG_PATH" "$BACK_PATH"; do
    if [ ! -d "$bootpath/$dir" ]; then
      mkdir -p "$bootpath/$dir"
      echo -e "${GREEN} 创建 $dir 文件夹成功!${RES}"
    fi
  done
  if [ ! -f "$bootpath/Dockerfile" ]; then
    echo -e "${GREEN} 创建 Dockerfile 成功!${RES}"
    createDockerfile
  fi
  if [ ! -f "$bootpath/.dockerignore" ]; then
    createDockerIgnore
  fi
}
init() {
  [ -z "$APP_ENTRY" ] && detect_py_entry
  createConfLogs
  if [ ! -f "$bootpath/$APP_ENTRY" ]; then
    echo -e "${RED} $bootpath 下未找到 $APP_ENTRY，退出脚本!${RES}"
    exit 1
  fi
}

# 删除docker同服务的镜像
deleteOldAllImage() {
  #  echo -e "${RED}要删除镜像手动 请手动删除 docker备份基于镜像备份${RES}"
  echo -e "${RED}清除当前docker镜像${RES}"
  arr=$(docker images | grep "${SERVICE_NAME}" | awk '{print $2}')
  #echo ================
  #echo docker image rmi -f "$SERVICE_NAME":"$arr"
  docker image rmi -f "$SERVICE_NAME":"$arr" >>/dev/null 2>&1
  #docker image ls
}
deleteServerNameAllImage() {
  echo -e "${RED}❌删除${SERVICE_NAME}镜像,只保留最新的${ReservedDockerImagesNum}个${RES}"
  echo -e "${RED}❌版本不同镜像id相同的需要手动进行删除${RES}"
  arr=$(docker images --no-trunc | grep "${SERVICE_NAME}" | tr -s ' ' | cut -d ' ' -f 3 | cut -d ':' -f 2)
  array=(${arr//\n/ })
  echo -e "${RED}❌当前备份镜像数量:${#array[*]}${RES}"
  if [ ${#array[*]} -ge ${ReservedDockerImagesNum} ]; then
    docker rmi -f $(docker images --no-trunc | grep "${SERVICE_NAME}" | tail -n +${ReservedDockerImagesNum} | tr -s ' ' | cut -d ' ' -f 3 | cut -d ':' -f 2)
  fi
}
# 打包docker镜像
# 已当前运行脚本的时间为版本号
buildImage() {
  docker build -t $SERVICE_NAME:$DATEVERSION .
  #  docker image ls
}

# 运行镜像（host 网络，挂载 data）
runImage() {
  local name="${SERVICE_NAME}-deploy"
  rmContainer -f || return 1
  echo -e "${GREEN}启动容器: $name $RES"
  docker run \
      --name "$name" \
      --network host \
      -v "$datapath":/app/data \
      --restart=always \
      --log-opt max-size=100m --log-opt max-file=10 \
      -d "$SERVICE_NAME:$DATEVERSION" || return 1
}
startContainer() {
  docker container start "${SERVICE_NAME}-deploy"
}
restartContainer() {
  docker container restart "${SERVICE_NAME}-deploy"
}
stopContainer() {
  docker container stop "${SERVICE_NAME}-deploy"
}
rmContainer() {
  local name="${SERVICE_NAME}-deploy" names
  [ -n "$SERVICE_NAME" ] || { echo "未设置服务名称" >&2; return 1; }
  names=$(docker container ls -a --format '{{.Names}}') || return 1
  if grep -Fxq -- "$name" <<< "$names"; then
    echo "删除容器: $name"
    docker container rm "$@" "$name" || return 1
  fi
}
showJarAllLog() {
  echo "${bootpath}"/logs/${LOG_FILENAME}
  tail -n 100 "${bootpath}"/logs/${LOG_FILENAME}
}

current() {
  echo
  echo -e "${PINK}当前时间:$(date +'%Y-%m-%d %T')${RES}"
  echo
}

dockerLogs() {
  local name="${SERVICE_NAME}-deploy"
  echo "查看 $name 容器日志"
  docker logs -f -t --tail=500 "$name"
}

var() {
  echo IP "$IP"
  echo 服务名称 "$SERVICE_NAME"
  echo 入口脚本 "${bootpath}/${SERVICE_PATH}"
  echo docker 镜像 "$SERVICE_NAME:$DATEVERSION"
  echo -e 宿主机 Python "${GREEN}$PYTHON_PATH${RES}"
  echo -e deploy 版本 "${GREEN}$version${RES}"
  echo data 目录 "$datapath"
  echo log 目录 "$logspath"
  echo -e "${GREEN}当前工作目录:${bootpath}${RES}"
  echo -e "当前脚本说明:" $PINK $INSTRUCTIONS $RES
  echo
}

getAppPid() {
  pid=$(ps -ef | grep "[p]ython.*${APP_ENTRY}" | awk '{print $2}')
  if [ -z "$pid" ]; then
    pid=$(ps -ef | grep "[p]ython3.*${APP_ENTRY}" | awk '{print $2}')
  fi
  count=$(echo "$pid" | wc -w)
  if [ "$count" -gt 1 ] 2>/dev/null; then
    echo "重名进程"
  else
    echo "$pid"
  fi
}
isPid() {
  echo "************** 查找进程($APP_ENTRY) ****************"
  ps -ef | grep "[p]ython.*${APP_ENTRY}"
  pid=$(getAppPid)
  echo "${bootpath}/${APP_ENTRY} 进程id: $pid"
  if [ -n "$pid" ]; then
    if [ "重名进程" = "$pid" ]; then
      echo -e "$RED存在多个 $APP_ENTRY 进程,请手动处理!$RES"
      exit 1
    fi
    echo "检测进程 Pid 不为空: $pid"
    kill -15 "$pid"
    for ((i = 1; i < 20; i++)); do
      pid=$(getAppPid)
      echo "等待 $APP_ENTRY 关闭, 等待次数:$i/20, Pid: $pid"
      sleep 1
      if [ -z "$pid" ] || [ "重名进程" = "$pid" ]; then break; fi
    done
    pid=$(getAppPid)
    if [ -n "$pid" ] && [ "重名进程" != "$pid" ]; then
      kill -9 "$pid"
      for ((i = 1; i < 10; i++)); do
        pid=$(getAppPid)
        echo "强制关闭, 等待次数:$i/10, Pid: $pid"
        sleep 1
        if [ -z "$pid" ] || [ "重名进程" = "$pid" ]; then break; fi
      done
    fi
    pid=$(getAppPid)
    if [ -n "$pid" ] && [ "重名进程" != "$pid" ]; then
      echo -e "\033[31m请手动处理!\033[0m"
    fi
  else
    echo -e "$RED进程不存在!$RES"
  fi
  echo "************** 关闭进程完毕 ****************"
}
runpython() {
  echo "************** 开始运行 Python 项目 ****************"
  (cd "$bootpath" && nohup $PYTHON_PATH "$APP_ENTRY" >> logs/run.log 2>&1 &)
  echo -e "$GREEN${bootpath}/${APP_ENTRY}$RES"
  echo "************** 运行完成 ****************"
}
backpython() {
  echo "📦************** 开始备份代码 ****************"
  mkdir -p "$backpath/$DATEVERSION"
  [ -f "$bootpath/$APP_ENTRY" ] && cp "$bootpath/$APP_ENTRY" "$backpath/$DATEVERSION/"
  [ -f "$bootpath/requirements.txt" ] && cp "$bootpath/requirements.txt" "$backpath/$DATEVERSION/"
  for d in "$bootpath"/*/; do
    [ -d "$d" ] || continue
    base=$(basename "$d")
    case "$base" in data|logs|back|.git) continue ;; esac
    cp -r "$d" "$backpath/$DATEVERSION/"
  done
  echo -e "$GREEN备份路径:back/${DATEVERSION}/ $RES"
  echo "📦************** 备份完成 ****************"
}
rmBackup() {
  echo "❌************** 清理过多备份 ****************"
  cd "$backpath" || exit
  # 备份目录名为时间戳如 202603061200，按时间升序最旧的在前
  for _ in $(seq 1 100); do
    count=$(find . -maxdepth 1 -type d -name '[0-9]*' 2>/dev/null | wc -l)
    [ "$count" -le "$ReservedBackupNum" ] 2>/dev/null && break
    OldDir=$(find . -maxdepth 1 -type d -name '[0-9]*' 2>/dev/null | sort | head -1)
    [ -z "$OldDir" ] && break
    rm -rf "$OldDir" && echo -e "$RED清理过时备份:$backpath/$OldDir$RES"
  done
  cd "$bootpath" || exit
  echo "❌************** 删除完成,默认保留 $ReservedBackupNum 个 ****************"
}

functionItems() {
  echo
  echo -e "$GREEN = 0. 🚀 部署单个 Docker 容器$RES"
  echo -e "$BLUE = 1. 🔄 重启容器 $SERVICE_NAME $RES"
  echo -e "$BLUE = 2. 🟢 启动容器 $SERVICE_NAME $RES"
  echo -e "$RED = 3. 🛑 停止容器 $SERVICE_NAME $RES"
  echo -e "$YELLOW = 4. 📝 查看 $SERVICE_NAME 容器日志(-f) $RES"
  echo -e "$BLUE = 5. ❌ 删除容器 $SERVICE_NAME $RES"
  echo -e "$YELLOW = 6. 🧱 创建 Dockerfile/.dockerignore、data、logs、back 目录 $RES"
#  echo -e "$GREEN = 7. 🟢 后台运行 Python 项目 ${bootpath}/${APP_ENTRY} $RES"
#  echo -e "$BLUE = 8. 📦 备份代码到 back 目录 $RES"
#  echo -e "$RED = 9. 🛑 结束后台 Python 进程 ${APP_ENTRY} $RES"
  echo
}
upgrade() {
  init
  backpython
  rmBackup
  deleteServerNameAllImage
  buildImage || return 1
  echo -e "${GREEN}📦打包镜像成功 ${SERVICE_NAME}${RES}"
  runImage || return 1
  echo -e "${GREEN} 🚀 运行镜像成功 🚀${RES}"
}
runpythons() {
  init
  isPid
  rmBackup
  backpython
  runpython
  sleep 2
  echo "************** 进程详情 **************"
  ps -ef | grep "[p]ython.*${APP_ENTRY}"
  pid=$(getAppPid)
  echo -e "${RED}Pid:$pid${RES}"
  echo "************** 后台启动 Python 完成！**************"
}

# shellcheck disable=SC2120
main() {
  functionItems
  read -p '⌨输入功能编号: (任意键退出)' input
  echo "输入编号:$input"
  echo ">>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>开始执行!!!"
  case $input in
  0)
    upgrade
    ;;
  1)
    restartContainer || return 1
    echo -e "${GREEN}重启容器${RES}"
    ;;
  2)
    startContainer || return 1
    echo -e "${GREEN}启动容器:${SERVICE_NAME}${RES}"
    ;;
  3)
    stopContainer || return 1
    echo -e "${GREEN}停止容器:${SERVICE_NAME}${RES}"
    ;;
  4)
    dockerLogs
    ;;
  5)
    rmContainer || return 1
    echo -e "${GREEN}删除容器:${SERVICE_NAME}${RES}"
    ;;
  6)
    createConfLogs
    if [ ! -f "$bootpath/Dockerfile" ]; then
      createDockerfile
      echo -e "${GREEN}Dockerfile 创建成功（Python 项目）$RES"
      cat Dockerfile
    else
      echo -e "${GREEN}已存在 Dockerfile，跳过$RES"
    fi
    [ ! -f "$bootpath/.dockerignore" ] && createDockerIgnore && echo -e "${GREEN}.dockerignore 创建成功$RES"
    ;;
#  7)
#    runpythons
#    ;;
#  8)
#    backpython
#    ;;
#  9)
#    isPid
#    ps -ef | grep "[p]ython.*${APP_ENTRY}"
#    ;;
  *)
    echo " _________________            "
    echo -e "${RED}< 退出脚本成功!... >${RES}"
    echo " -----------------            "
    echo "        \   ^__^              "
    echo "         \  (oo)\_______      "
    echo "            (__)\       )\/\  "
    echo "                ||----w |     "
    echo "                ||     ||     "
    exit 0
    ;;
  esac
}
echo -e "${YELLOW}当前工作目录:${bootpath}${RES}"
#查看目录文件
cd "$bootpath" || exit
ls -all
#当前时间
current
#变量值
var

# 判断是自动部署还是手动部署
if [ "$AUTOMATIC" = true ] || [ "$1" = "devops" ]; then
  if [ "docker" = "$DEVOPSMODE" ]; then
    upgrade
  else
    runpythons
  fi
else
  while true; do
    main
    sleep 1
  done
fi

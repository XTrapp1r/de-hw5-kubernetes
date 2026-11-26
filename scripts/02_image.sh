#!/usr/bin/env bash
LOGFILE="$(cd "$(dirname "$0")/.." && pwd)/logs/02_image.log"; : > "$LOGFILE"
source "$(dirname "$0")/lib.sh"

note "Код расчёта из ДЗ-3 без изменений"
run "md5 -r src/mrlib.py src/mr_skills.py ../hw3/src/mrlib.py ../hw3/src/mr_skills.py"
run "diff -s src/mr_skills.py ../hw3/src/mr_skills.py; diff -s src/mrlib.py ../hw3/src/mrlib.py"

note "Dockerfile и сборка"
run "cat Dockerfile .dockerignore requirements.txt"
run "docker build --no-cache --progress=plain -t hw5/skills:1.0 . 2>&1 | grep -vE '^#[0-9]+ (sha256|extracting|resolve|transferring|\[auth\])'"
run "docker images hw5/skills"
run "docker image inspect hw5/skills:1.0 --format 'id {{.Id}} arch {{.Architecture}} user {{.Config.User}} cmd {{.Config.Cmd}}'"
run "docker run --rm hw5/skills:1.0 python -c 'import sys, boto3; print(\"python\", sys.version.split()[0], \"boto3\", boto3.__version__)'"
run "docker run --rm hw5/skills:1.0 ls -l src"

note "Загрузка образа в узлы kind"
run "kind load docker-image hw5/skills:1.0 --name hw5"
run "for n in hw5-control-plane hw5-worker hw5-worker2; do echo \"\$n: \$(docker exec \$n crictl images | grep hw5/skills)\"; done"

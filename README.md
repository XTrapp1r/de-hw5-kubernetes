# ДЗ-5. Kubernetes: ресурсы, планирование, квоты

Апрелков Михаил, ИИИ-3-ИнжДан-1-5. Вариант 6 из ДЗ-3 (C/C++).

Отчёт: [report/Aprelkov_HW5_report.pdf](report/Aprelkov_HW5_report.pdf)

- `Dockerfile`, `src/mr_skills.py`, `src/mrlib.py` — образ с расчётом пар навыков из ДЗ-3 (код не менялся)
- `src/k8s_run.py` — запуск расчёта в поде и замер памяти по cgroup, `src/k8s_part.py`, `src/k8s_merge.py` — расчёт по частям файла и слияние
- `k8s/` — манифесты: кластер kind, RustFS в кластере, Job с пределами памяти, Indexed Job, PriorityClass, ResourceQuota
- `scripts/` — шаги, `logs/` — их вывод и журналы подов (`logs/jobs/`), `results/` — CSV, полученные в кластере

Запуск:

```bash
brew install kind kubectl
./run_all.sh
python3 report/make_report.py
```

Нужен Docker Desktop и RustFS со стенда ДЗ-2 (`infra/stand.sh up`).

"""Часть 2 УИР 3: имитационное моделирование и аналитическая проверка ЗСеМО и РСеМО (вариант 33/3)."""
from heapq import heappop, heappush
from pathlib import Path
import csv
import json
import math
import numpy as np
from scipy.stats import t
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, Circle, FancyArrowPatch

from simulation import h2_parameters

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'results'
MODELS = ROOT / 'models'

# Вариант 33/3 (Таблица 1 строка 33, Таблица 2 строка 3, Модель M3):
# n = 4 узла, k = [2, 1, 1, 1], неэкспоненциальный узел = У3 (индекс 2)
# p10 = 0.25, p12 = 0.25, p13 = 0.25, p14 = 0.25
# b = [4.0, 2.5, 14.0, 5.0] с
VARIANT = dict(
    name='33/3',
    A=33,
    B=3,
    model_type='M3',
    n_nodes=4,
    k=[2, 1, 1, 1],
    b=[4.0, 2.5, 14.0, 5.0],
    nonexp_node=2,  # 0-based index => У3
    p10=0.25,
    p12=0.25,
    p13=0.25,
    p14=0.25,
    alphas=[4.0, 1.0, 1.0, 1.0],
)

LAW_LABELS = {'M': 'Экспоненциальный', 'E2': 'Эрланг-2', 'H2': 'Гиперэксп. (КВ=2)'}
ARR_LABELS = {'M': 'Простейший (КВ=1)', 'D': 'Детерминированный (КВ=0)'}


def write_csv(name, rows):
    if not rows:
        return
    with (OUT / name).open('w', encoding='utf-8-sig', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(dict.fromkeys(k for r in rows for k in r)))
        w.writeheader()
        w.writerows(rows)


def sample_one(rng, law, mean, cv=2.0):
    if law == 'M':
        return float(rng.exponential(mean))
    if law == 'E2':
        return float(rng.gamma(2.0, mean / 2.0))
    if law == 'H2':
        p, fast, slow = h2_parameters(mean, cv)
        return float(rng.exponential(fast if rng.random() < p else slow))
    if law == 'D':
        return float(mean)
    raise ValueError(f'Неизвестный закон: {law}')


def exact_closed_exp(k, alphas, b, M_max):
    """Точное аналитическое решение экспоненциальной ЗСеМО (алгоритм Бузена)."""
    n = len(k)
    y = [alphas[i] * b[i] for i in range(n)]

    def f_node(i, m):
        denom = 1.0
        for j in range(1, m + 1):
            denom *= min(j, k[i])
        return (y[i] ** m) / denom

    # Свертка по всем узлам
    G = [1.0] + [0.0] * M_max
    for i in range(n):
        G_new = [0.0] * (M_max + 1)
        for m in range(M_max + 1):
            G_new[m] = sum(f_node(i, j) * G[m - j] for j in range(m + 1))
        G = G_new

    # Свертка без узла i для маргинальных распределений p_i(m | M)
    G_minus = []
    for skip in range(n):
        Gm = [1.0] + [0.0] * M_max
        for i in range(n):
            if i == skip:
                continue
            G_new = [0.0] * (M_max + 1)
            for m in range(M_max + 1):
                G_new[m] = sum(f_node(i, j) * Gm[m - j] for j in range(m + 1))
            Gm = G_new
        G_minus.append(Gm)

    out = {}
    for M in range(1, M_max + 1):
        X = G[M - 1] / G[M]
        T_net = M / X
        nodes = []
        W_net = 0.0
        L_q_net = 0.0
        for i in range(n):
            probs = [f_node(i, j) * G_minus[i][M - j] / G[M] for j in range(M + 1)]
            L_i = sum(j * p for j, p in enumerate(probs))
            Lq_i = sum(max(j - k[i], 0) * p for j, p in enumerate(probs))
            U_i = sum(min(j, k[i]) * p for j, p in enumerate(probs)) / k[i]
            X_i = alphas[i] * X
            T_i = L_i / X_i
            W_i = Lq_i / X_i
            W_net += alphas[i] * W_i
            L_q_net += Lq_i
            nodes.append(dict(
                node=i + 1, utilization=U_i, queue=Lq_i, number=L_i,
                throughput=X_i, wait=W_i, sojourn=T_i
            ))
        out[M] = dict(
            M=M, throughput=X, sojourn=T_net, wait=W_net,
            queue=L_q_net, number=float(M), nodes=nodes
        )
    return out


def exact_open_exp(k, alphas, b, lam0):
    """Точное аналитическое решение экспоненциальной РСеМО (теорема Джексона)."""
    n = len(k)
    nodes = []
    L_net = 0.0
    Lq_net = 0.0
    W_net = 0.0
    T_net = 0.0
    for i in range(n):
        lam_i = lam0 * alphas[i]
        a_i = lam_i * b[i]
        rho_i = a_i / k[i]
        if rho_i >= 1.0:
            raise ValueError(f'Узел {i+1} перегружен: rho={rho_i:.4f}')
        ki = k[i]
        terms = [(a_i ** m) / math.factorial(m) for m in range(ki)]
        tail = (a_i ** ki) / (math.factorial(ki) * (1.0 - rho_i))
        p0 = 1.0 / (sum(terms) + tail)
        p_wait = tail * p0
        Lq_i = p_wait * rho_i / (1.0 - rho_i)
        L_i = Lq_i + a_i
        W_i = Lq_i / lam_i
        T_i = W_i + b[i]
        L_net += L_i
        Lq_net += Lq_i
        W_net += alphas[i] * W_i
        T_net += alphas[i] * T_i
        nodes.append(dict(
            node=i + 1, utilization=rho_i, queue=Lq_i, number=L_i,
            throughput=lam_i, wait=W_i, sojourn=T_i
        ))
    return dict(
        lam0=lam0, throughput=lam0, sojourn=T_net, wait=W_net,
        queue=Lq_net, number=L_net, nodes=nodes
    )


def simulate_closed(k, b, laws, M, n_cycles=40_000, warmup_cycles=8_000,
                    p_probs=(0.25, 0.25, 0.25, 0.25), seed=2026, record_samples=False):
    """Событийная имитация замкнутой сети M3 (FIFO, без прерываний).

    Цикл заявки: момент выхода из «0» (вход в У1) до возврата в «0».
    Время пребывания в сети T_сети — длительность полного цикла;
    время ожидания в сети W_сети — суммарное ожидание в очередях за цикл.
    """
    n = len(k)
    rng = np.random.default_rng(seed)
    cum_p = np.cumsum(p_probs)

    # Состояние каждого узла: число занятых приборов, очередь [(job_id, arr_time)]
    busy = [0] * n
    queues = [[] for _ in range(n)]

    # Статистика по узлам (интегралы площадей с момента warmup_time)
    last_t = 0.0
    measuring = False
    t_start = 0.0
    q_area = [0.0] * n
    b_area = [0.0] * n
    node_w_sum = [0.0] * n
    node_w_sq = [0.0] * n
    node_t_sum = [0.0] * n
    node_t_sq = [0.0] * n
    node_cnt = [0] * n

    # Статистика по циклам (возвратам в «0»)
    total_cycles = 0
    meas_cycles = 0
    net_t_sum = 0.0
    net_t_sq = 0.0
    net_w_sum = 0.0
    net_w_sq = 0.0

    # Информация о текущем цикле каждой заявки
    cycle_start = [0.0] * M
    cycle_wait = [0.0] * M
    cycle_meas = [False] * M

    sample_net_t = [] if record_samples else None
    sample_net_w = [] if record_samples else None
    sample_u3_t = [] if record_samples else None
    sample_u3_w = [] if record_samples else None

    # Календарь событий: (time, seq, node_idx, job_id, arr_to_node, wait_in_node)
    events = []
    seq = 0

    def enter_node(now, node, job_id):
        nonlocal seq
        if busy[node] < k[node]:
            busy[node] += 1
            dur = sample_one(rng, laws[node], b[node])
            seq += 1
            heappush(events, (now + dur, seq, node, job_id, now, 0.0))
        else:
            queues[node].append((job_id, now))

    # Изначально все M заявок стартуют в У1 в момент t=0
    for j in range(M):
        enter_node(0.0, 0, j)

    while meas_cycles < n_cycles:
        now, _, node, job_id, arr_t, w_node = heappop(events)
        if measuring:
            dt = now - last_t
            if dt > 0.0:
                for i in range(n):
                    q_area[i] += len(queues[i]) * dt
                    b_area[i] += busy[i] * dt
            t_node = now - arr_t
            node_cnt[node] += 1
            node_w_sum[node] += w_node
            node_w_sq[node] += w_node * w_node
            node_t_sum[node] += t_node
            node_t_sq[node] += t_node * t_node
            if record_samples and node == 2 and len(sample_u3_t) < 60_000:
                sample_u3_t.append(t_node)
                sample_u3_w.append(w_node)
        last_t = now
        cycle_wait[job_id] += w_node

        # Освобождение прибора и запуск следующей заявки из FIFO-очереди узла
        if queues[node]:
            next_job, next_arr = queues[node].pop(0)
            dur = sample_one(rng, laws[node], b[node])
            seq += 1
            heappush(events, (now + dur, seq, node, next_job, next_arr, now - next_arr))
        else:
            busy[node] -= 1

        # Маршрутизация модели M3
        if node == 0:
            u = rng.random()
            if u < cum_p[0]:
                # Выход в «0» и немедленное возвращение в У1
                total_cycles += 1
                if not measuring and total_cycles >= warmup_cycles:
                    measuring = True
                    t_start = now
                    last_t = now
                elif measuring and cycle_meas[job_id]:
                    meas_cycles += 1
                    ct = now - cycle_start[job_id]
                    cw = cycle_wait[job_id]
                    net_t_sum += ct
                    net_t_sq += ct * ct
                    net_w_sum += cw
                    net_w_sq += cw * cw
                    if record_samples and len(sample_net_t) < 60_000:
                        sample_net_t.append(ct)
                        sample_net_w.append(cw)
                cycle_start[job_id] = now
                cycle_wait[job_id] = 0.0
                cycle_meas[job_id] = measuring
                enter_node(now, 0, job_id)
            elif u < cum_p[1]:
                enter_node(now, 1, job_id)
            elif u < cum_p[2]:
                enter_node(now, 2, job_id)
            else:
                enter_node(now, 3, job_id)
        else:
            enter_node(now, 0, job_id)

    elapsed = last_t - t_start
    X_net = meas_cycles / elapsed
    T_net = net_t_sum / meas_cycles
    W_net = net_w_sum / meas_cycles
    T_var = max(0.0, net_t_sq / meas_cycles - T_net * T_net)
    W_var = max(0.0, net_w_sq / meas_cycles - W_net * W_net)
    T_cv = math.sqrt(T_var) / T_net if T_net > 0 else 0.0
    W_cv = math.sqrt(W_var) / W_net if W_net > 0 else 0.0

    nodes = []
    Lq_total = 0.0
    L_total = 0.0
    for i in range(n):
        U_i = b_area[i] / (elapsed * k[i])
        Lq_i = q_area[i] / elapsed
        L_i = Lq_i + b_area[i] / elapsed
        X_i = node_cnt[i] / elapsed
        W_i = node_w_sum[i] / node_cnt[i]
        T_i = node_t_sum[i] / node_cnt[i]
        W_i_std = math.sqrt(max(0.0, node_w_sq[i] / node_cnt[i] - W_i * W_i))
        T_i_std = math.sqrt(max(0.0, node_t_sq[i] / node_cnt[i] - T_i * T_i))
        Lq_total += Lq_i
        L_total += L_i
        nodes.append(dict(
            node=i + 1, utilization=U_i, queue=Lq_i, number=L_i,
            throughput=X_i, wait=W_i, sojourn=T_i,
            wait_cv=W_i_std / W_i if W_i > 0 else 0.0,
            sojourn_cv=T_i_std / T_i if T_i > 0 else 0.0,
        ))

    res = dict(
        M=M, throughput=X_net, sojourn=T_net, wait=W_net,
        sojourn_cv=T_cv, wait_cv=W_cv,
        queue=Lq_total, number=L_total, elapsed=elapsed, nodes=nodes
    )
    samples = dict(net_t=sample_net_t, net_w=sample_net_w, u3_t=sample_u3_t, u3_w=sample_u3_w) if record_samples else None
    return res, samples


def simulate_open(k, b, laws, lam0, arrival_law='M', n_departures=40_000, warmup_departures=8_000,
                  p_probs=(0.25, 0.25, 0.25, 0.25), seed=2026, record_samples=False):
    """Событийная имитация разомкнутой сети M3 (FIFO, без прерываний, неограниченные буферы)."""
    n = len(k)
    rng = np.random.default_rng(seed)
    cum_p = np.cumsum(p_probs)
    mean_arr = 1.0 / lam0

    busy = [0] * n
    queues = [[] for _ in range(n)]

    last_t = 0.0
    measuring = False
    t_start = 0.0
    q_area = [0.0] * n
    b_area = [0.0] * n
    node_w_sum = [0.0] * n
    node_w_sq = [0.0] * n
    node_t_sum = [0.0] * n
    node_t_sq = [0.0] * n
    node_cnt = [0] * n

    total_dep = 0
    meas_dep = 0
    net_t_sum = 0.0
    net_t_sq = 0.0
    net_w_sum = 0.0
    net_w_sq = 0.0

    # Информация о заявках в системе: job_id -> [enter_net_t, wait_acc, is_meas]
    jobs = {}
    next_job_id = 0

    sample_net_t = [] if record_samples else None
    sample_net_w = [] if record_samples else None
    sample_u3_t = [] if record_samples else None
    sample_u3_w = [] if record_samples else None

    # События: (time, seq, kind, node, job_id, arr_to_node, wait_in_node)
    # kind: 0 = завершение в узле (приоритет при равенстве времени), 1 = внешнее поступление
    events = []
    seq = 0

    def schedule_arrival(now):
        nonlocal seq
        dt = sample_one(rng, arrival_law, mean_arr)
        seq += 1
        heappush(events, (now + dt, seq, 1, 0, -1, 0.0, 0.0))

    def enter_node(now, node, job_id):
        nonlocal seq
        if busy[node] < k[node]:
            busy[node] += 1
            dur = sample_one(rng, laws[node], b[node])
            seq += 1
            heappush(events, (now + dur, seq, 0, node, job_id, now, 0.0))
        else:
            queues[node].append((job_id, now))

    schedule_arrival(0.0)

    while meas_dep < n_departures:
        now, _, kind, node, job_id, arr_t, w_node = heappop(events)
        if measuring:
            dt = now - last_t
            if dt > 0.0:
                for i in range(n):
                    q_area[i] += len(queues[i]) * dt
                    b_area[i] += busy[i] * dt
        last_t = now

        if kind == 1:
            # Внешнее поступление в У1
            schedule_arrival(now)
            jid = next_job_id
            next_job_id += 1
            jobs[jid] = [now, 0.0, measuring]
            enter_node(now, 0, jid)
        else:
            # Завершение обслуживания в узле
            if measuring:
                t_node = now - arr_t
                node_cnt[node] += 1
                node_w_sum[node] += w_node
                node_w_sq[node] += w_node * w_node
                node_t_sum[node] += t_node
                node_t_sq[node] += t_node * t_node
                if record_samples and node == 2 and len(sample_u3_t) < 60_000:
                    sample_u3_t.append(t_node)
                    sample_u3_w.append(w_node)
            jobs[job_id][1] += w_node

            if queues[node]:
                nj, na = queues[node].pop(0)
                dur = sample_one(rng, laws[node], b[node])
                seq += 1
                heappush(events, (now + dur, seq, 0, node, nj, na, now - na))
            else:
                busy[node] -= 1

            if node == 0:
                u = rng.random()
                if u < cum_p[0]:
                    # Выход из сети в «0»
                    enter_t, w_acc, is_m = jobs.pop(job_id)
                    total_dep += 1
                    if not measuring and total_dep >= warmup_departures:
                        measuring = True
                        t_start = now
                        last_t = now
                    elif measuring and is_m:
                        meas_dep += 1
                        ct = now - enter_t
                        net_t_sum += ct
                        net_t_sq += ct * ct
                        net_w_sum += w_acc
                        net_w_sq += w_acc * w_acc
                        if record_samples and len(sample_net_t) < 60_000:
                            sample_net_t.append(ct)
                            sample_net_w.append(w_acc)
                elif u < cum_p[1]:
                    enter_node(now, 1, job_id)
                elif u < cum_p[2]:
                    enter_node(now, 2, job_id)
                else:
                    enter_node(now, 3, job_id)
            else:
                enter_node(now, 0, job_id)

    elapsed = last_t - t_start
    X_net = meas_dep / elapsed
    T_net = net_t_sum / meas_dep
    W_net = net_w_sum / meas_dep
    T_var = max(0.0, net_t_sq / meas_dep - T_net * T_net)
    W_var = max(0.0, net_w_sq / meas_dep - W_net * W_net)
    T_cv = math.sqrt(T_var) / T_net if T_net > 0 else 0.0
    W_cv = math.sqrt(W_var) / W_net if W_net > 0 else 0.0

    nodes = []
    Lq_total = 0.0
    L_total = 0.0
    for i in range(n):
        U_i = b_area[i] / (elapsed * k[i])
        Lq_i = q_area[i] / elapsed
        L_i = Lq_i + b_area[i] / elapsed
        X_i = node_cnt[i] / elapsed
        W_i = node_w_sum[i] / node_cnt[i]
        T_i = node_t_sum[i] / node_cnt[i]
        W_i_std = math.sqrt(max(0.0, node_w_sq[i] / node_cnt[i] - W_i * W_i))
        T_i_std = math.sqrt(max(0.0, node_t_sq[i] / node_cnt[i] - T_i * T_i))
        Lq_total += Lq_i
        L_total += L_i
        nodes.append(dict(
            node=i + 1, utilization=U_i, queue=Lq_i, number=L_i,
            throughput=X_i, wait=W_i, sojourn=T_i,
            wait_cv=W_i_std / W_i if W_i > 0 else 0.0,
            sojourn_cv=T_i_std / T_i if T_i > 0 else 0.0,
        ))

    res = dict(
        lam0=lam0, throughput=X_net, sojourn=T_net, wait=W_net,
        sojourn_cv=T_cv, wait_cv=W_cv,
        queue=Lq_total, number=L_total, elapsed=elapsed, nodes=nodes
    )
    samples = dict(net_t=sample_net_t, net_w=sample_net_w, u3_t=sample_u3_t, u3_w=sample_u3_w) if record_samples else None
    return res, samples


def aggregate_runs(runs):
    """Усреднение независимых прогонов и расчёт 95% ДИ по t-распределению."""
    R = len(runs)
    t_crit = float(t.ppf(0.975, R - 1)) if R > 1 else 0.0

    def stat(vals):
        arr = np.asarray(vals, dtype=float)
        mean = float(arr.mean())
        ci = float(t_crit * arr.std(ddof=1) / math.sqrt(R)) if R > 1 else 0.0
        return mean, ci

    out = {}
    for key in ['throughput', 'sojourn', 'wait', 'sojourn_cv', 'wait_cv', 'queue', 'number']:
        m, ci = stat([r[key] for r in runs])
        out[key] = m
        out[key + '_ci'] = ci

    nodes = []
    for idx in range(len(runs[0]['nodes'])):
        nd = dict(node=idx + 1)
        for key in ['utilization', 'queue', 'number', 'throughput', 'wait', 'sojourn', 'wait_cv', 'sojourn_cv']:
            m, ci = stat([r['nodes'][idx][key] for r in runs])
            nd[key] = m
            nd[key + '_ci'] = ci
        nodes.append(nd)
    out['nodes'] = nodes
    return out


def export_gpss_networks():
    """Генерация текстовых GPSS World моделей для ЗСеМО и РСеМО (вариант 33/3)."""
    MODELS.mkdir(exist_ok=True)
    hyper_proc = """
PROCEDURE Hyper(Stream,Mean,CV) BEGIN
    TEMPORARY Prob;
    Prob = (1+SQR((CV#CV-1)/(CV#CV+1)))/2;
    IF (Uniform(Stream,0,1) < Prob) THEN
        RETURN Exponential(Stream,0,Mean/(2#Prob));
    ELSE RETURN Exponential(Stream,0,Mean/(2#(1-Prob)));
END;
"""
    u3_expr = {
        'M': '(Exponential(13,0,14))',
        'E2': '(Exponential(13,0,7)+Exponential(14,0,7))',
        'H2': '(Hyper(13,14,2))',
    }

    for tag, law in [('exp', 'M'), ('e2', 'E2'), ('h2', 'H2')]:
        closed_txt = f"""* ЗСеМО (Модель M3, вариант 33/3), обслуживание в У3: {LAW_LABELS[law]}
* k = (2, 1, 1, 1); b = (4, 2.5, 14, 5) с; p10=p12=p13=p14=0.25; M = 8 заявок.
Node1   STORAGE 2
Node2   STORAGE 1
Node3   STORAGE 1
Node4   STORAGE 1
NetStay TABLE M1,0,10,200
U3Stay  TABLE P2,0,5,200
Route   FUNCTION RN1,D4
0.25,1/0.50,2/0.75,3/1.00,4

        GENERATE ,,,8           ; генерация M=8 циркулирующих заявок
Cycle   MARK                    ; начало цикла прохождения сети
GoU1    QUEUE Q1
        ENTER Node1
        DEPART Q1
        ADVANCE (Exponential(11,0,4))
        LEAVE Node1
        TRANSFER FN,Route       ; маршрутизация из У1: 0/У2/У3/У4
        TRANSFER ,Done          ; p10=0.25 -> выход в «0»
        TRANSFER ,GoU2          ; p12=0.25 -> У2
        TRANSFER ,GoU3          ; p13=0.25 -> У3
        TRANSFER ,GoU4          ; p14=0.25 -> У4

GoU2    QUEUE Q2
        ENTER Node2
        DEPART Q2
        ADVANCE (Exponential(12,0,2.5))
        LEAVE Node2
        TRANSFER ,GoU1

GoU3    ASSIGN 1,AC1            ; метка входа в У3
        QUEUE Q3
        ENTER Node3
        DEPART Q3
        ADVANCE {u3_expr[law]}
        LEAVE Node3
        ASSIGN 2,(AC1-P1)
        TABULATE U3Stay
        TRANSFER ,GoU1

GoU4    QUEUE Q4
        ENTER Node4
        DEPART Q4
        ADVANCE (Exponential(15,0,5))
        LEAVE Node4
        TRANSFER ,GoU1

Done    TABULATE NetStay        ; фиксация времени цикла в сети
        SAVEVALUE Cycles+,1
        TEST GE X$Cycles,40000,Cycle
        TERMINATE 1
{hyper_proc if law == 'H2' else ''}
        START 1
"""
        (MODELS / f'N_closed_{tag}.gps').write_text(closed_txt, encoding='utf-8')

    for tag, law, arr_expr, arr_desc in [
        ('exp', 'M', '(Exponential(10,0,15.841584))', 'Простейший, lambda0=0.063125 с^-1 (M=4)'),
        ('e2', 'E2', '(Exponential(10,0,15.841584))', 'Простейший, lambda0=0.063125 с^-1 (M=4)'),
        ('h2', 'H2', '(Exponential(10,0,15.841584))', 'Простейший, lambda0=0.063125 с^-1 (M=4)'),
        ('det', 'M', '15.841584', 'Детерминированный, lambda0=0.063125 с^-1 (M=4)'),
    ]:
        open_txt = f"""* РСеМО (Модель M3, вариант 33/3), вход: {arr_desc}; У3: {LAW_LABELS[law]}
* k = (2, 1, 1, 1); b = (4, 2.5, 14, 5) с; p10=p12=p13=p14=0.25.
Node1   STORAGE 2
Node2   STORAGE 1
Node3   STORAGE 1
Node4   STORAGE 1
NetStay TABLE M1,0,10,200
U3Stay  TABLE P2,0,5,200
Route   FUNCTION RN1,D4
0.25,1/0.50,2/0.75,3/1.00,4

        GENERATE {arr_expr}     ; поступление заявок из источника «0»
        MARK
GoU1    QUEUE Q1
        ENTER Node1
        DEPART Q1
        ADVANCE (Exponential(11,0,4))
        LEAVE Node1
        TRANSFER FN,Route
        TRANSFER ,Exit          ; p10=0.25 -> выход из сети
        TRANSFER ,GoU2          ; p12=0.25 -> У2
        TRANSFER ,GoU3          ; p13=0.25 -> У3
        TRANSFER ,GoU4          ; p14=0.25 -> У4

GoU2    QUEUE Q2
        ENTER Node2
        DEPART Q2
        ADVANCE (Exponential(12,0,2.5))
        LEAVE Node2
        TRANSFER ,GoU1

GoU3    ASSIGN 1,AC1
        QUEUE Q3
        ENTER Node3
        DEPART Q3
        ADVANCE {u3_expr[law]}
        LEAVE Node3
        ASSIGN 2,(AC1-P1)
        TABULATE U3Stay
        TRANSFER ,GoU1

GoU4    QUEUE Q4
        ENTER Node4
        DEPART Q4
        ADVANCE (Exponential(15,0,5))
        LEAVE Node4
        TRANSFER ,GoU1

Exit    TABULATE NetStay
        TERMINATE 1
{hyper_proc if law == 'H2' else ''}
        START 40000
"""
        (MODELS / f'N_open_{tag}.gps').write_text(open_txt, encoding='utf-8')


def draw_network_graphs():
    """Рисует графы ЗСеМО и РСеМО модели M3 (вариант 33/3) с параметрами узлов и дуг."""
    plt.rcParams.update({'font.family': 'DejaVu Sans', 'font.size': 9.5})
    fig, axs = plt.subplots(1, 2, figsize=(12.2, 4.6))

    for ax, is_open, title in [
        (axs[0], False, 'Замкнутая СеМО (ЗСеМО, модель М3)'),
        (axs[1], True, 'Разомкнутая СеМО (РСеМО, модель М3)'),
    ]:
        ax.set_xlim(-2.6, 5.8)
        ax.set_ylim(-2.5, 2.5)
        ax.axis('off')
        ax.set_title(title, fontsize=11, fontweight='bold', pad=8)

        # Координаты узлов
        pos = {
            0: (-1.8, 0.0),   # «0»
            1: (0.4, 0.0),    # У1
            2: (3.6, 1.55),   # У2
            3: (3.6, 0.0),    # У3
            4: (3.6, -1.55),  # У4
        }

        # Источник/сток «0»
        if is_open:
            ax.add_patch(FancyBboxPatch((-2.45, -0.42), 1.05, 0.84,
                                        boxstyle='round,pad=0.08', fc='#f3f4f6', ec='#374151', lw=1.3))
            ax.text(-1.92, 0.08, '«0»', ha='center', va='center', fontweight='bold', fontsize=10)
            ax.text(-1.92, -0.22, 'λ₀', ha='center', va='center', fontsize=9, color='#1d4ed8')
        else:
            ax.add_patch(Circle(pos[0], 0.34, fc='#f3f4f6', ec='#374151', lw=1.3, ls='--'))
            ax.text(pos[0][0], pos[0][1], '«0»', ha='center', va='center', fontweight='bold', fontsize=9.5)
            ax.text(pos[0][0], -0.68, 'M заявок', ha='center', va='center', fontsize=8.5, color='#1d4ed8')

        # Узлы У1..У4
        node_info = [
            (1, 'У1', 'k₁=2, b₁=4 с\nα₁=4, D₁=8 с', '#dbeafe', '#1e40af'),
            (2, 'У2', 'k₂=1, b₂=2,5 с\nα₂=1, D₂=2,5 с', '#dcfce7', '#166534'),
            (3, 'У3*', 'k₃=1, b₃=14 с\nα₃=1, D₃=14 с', '#fee2e2', '#991b1b'),
            (4, 'У4', 'k₄=1, b₄=5 с\nα₄=1, D₄=5 с', '#fef9c3', '#854d0e'),
        ]
        for idx, lbl, desc, fc, ec in node_info:
            x, y = pos[idx]
            ax.add_patch(Circle((x, y), 0.42, fc=fc, ec=ec, lw=1.6, zorder=3))
            ax.text(x, y, lbl, ha='center', va='center', fontweight='bold', fontsize=10.5, color=ec, zorder=4)
            if idx == 1:
                ax.text(x, -0.82, desc, ha='center', va='top', fontsize=8.2, color='#111827')
            else:
                ax.text(x + 0.58, y, desc, ha='left', va='center', fontsize=8.2, color='#111827')

        def arrow(p1, p2, rad=0.18, lbl='', lpos=(0, 0), color='#374151'):
            a = FancyArrowPatch(p1, p2, connectionstyle=f'arc3,rad={rad}',
                                arrowstyle='-|>', mutation_scale=12, lw=1.2, color=color,
                                shrinkA=24, shrinkB=24, zorder=2)
            ax.add_patch(a)
            if lbl:
                ax.text(lpos[0], lpos[1], lbl, ha='center', va='center', fontsize=8.3, color=color,
                        bbox=dict(boxstyle='round,pad=0.12', fc='white', ec='none', alpha=0.85))

        # Дуги 0 <-> У1
        arrow(pos[0], pos[1], rad=-0.28, lbl='1', lpos=(-0.7, 0.56))
        arrow(pos[1], pos[0], rad=-0.28, lbl='p₁₀=0,25', lpos=(-0.7, -0.56))

        # Дуги У1 <-> У2, У3, У4
        arrow(pos[1], pos[2], rad=-0.16, lbl='p₁₂=0,25', lpos=(1.85, 1.18))
        arrow(pos[2], pos[1], rad=-0.16, lbl='1', lpos=(2.25, 0.62))

        arrow(pos[1], pos[3], rad=-0.15, lbl='p₁₃=0,25', lpos=(2.0, 0.28))
        arrow(pos[3], pos[1], rad=-0.15, lbl='1', lpos=(2.0, -0.28))

        arrow(pos[1], pos[4], rad=0.16, lbl='p₁₄=0,25', lpos=(1.85, -1.18))
        arrow(pos[4], pos[1], rad=0.16, lbl='1', lpos=(2.25, -0.62))

        ax.text(3.6, -2.35, '* У3 — «узкое место» и узел с неэкспоненциальным обслуживанием',
                ha='center', va='center', fontsize=8, style='italic', color='#991b1b')

    fig.tight_layout()
    fig.savefig(OUT / 'net_graphs.svg', bbox_inches='tight')
    fig.savefig(OUT / 'net_graphs.png', dpi=160, bbox_inches='tight')
    plt.close(fig)


def self_check():
    """Проверка имитатора сетей на точном решении Бузена (ЗСеМО) и Джексона (РСеМО)."""
    k, alphas, b = VARIANT['k'], VARIANT['alphas'], VARIANT['b']
    laws = ['M', 'M', 'M', 'M']

    ex_c = exact_closed_exp(k, alphas, b, 6)[4]
    sim_c, _ = simulate_closed(k, b, laws, M=4, n_cycles=25_000, warmup_cycles=3_000, seed=101)
    assert abs(sim_c['throughput'] / ex_c['throughput'] - 1) < 0.025, (sim_c['throughput'], ex_c['throughput'])
    assert abs(sim_c['sojourn'] / ex_c['sojourn'] - 1) < 0.025, (sim_c['sojourn'], ex_c['sojourn'])
    assert abs(sim_c['nodes'][2]['utilization'] / ex_c['nodes'][2]['utilization'] - 1) < 0.025

    lam0 = 0.055  # rho3 = 0.77
    ex_o = exact_open_exp(k, alphas, b, lam0)
    sim_o, _ = simulate_open(k, b, laws, lam0=lam0, arrival_law='M', n_departures=25_000, warmup_departures=3_000, seed=202)
    assert abs(sim_o['sojourn'] / ex_o['sojourn'] - 1) < 0.05, (sim_o['sojourn'], ex_o['sojourn'])
    assert abs(sim_o['nodes'][2]['utilization'] / ex_o['nodes'][2]['utilization'] - 1) < 0.03
    print('Самопроверка сетевых моделей (Бузен ЗСеМО и Джексон РСеМО) пройдена.')


def run_all(n_cycles=30_000, warmup=6_000, repeats=6):
    OUT.mkdir(exist_ok=True)
    k, alphas, b = VARIANT['k'], VARIANT['alphas'], VARIANT['b']
    laws_exp = ['M', 'M', 'M', 'M']
    Lmax = 1.0 / max(alphas[i] * b[i] / k[i] for i in range(4))  # 1/14

    print('Экспорт GPSS-моделей и графов СеМО...', flush=True)
    export_gpss_networks()
    draw_network_graphs()

    # --- 3.1. ЗСеМО экспоненциальная: варьирование M = 1..14 ---
    print('Этап 3.1: ЗСеМО по числу заявок M = 1..14...', flush=True)
    M_list = list(range(1, 15))
    exact_closed_map = exact_closed_exp(k, alphas, b, max(M_list))
    closed_sweep = []
    for M in M_list:
        runs = [simulate_closed(k, b, laws_exp, M, n_cycles, warmup, seed=7000 + M * 100 + r)[0]
                for r in range(repeats)]
        agg = aggregate_runs(runs)
        ex = exact_closed_map[M]
        agg['M'] = M
        agg['exact_throughput'] = ex['throughput']
        agg['exact_sojourn'] = ex['sojourn']
        agg['exact_wait'] = ex['wait']
        agg['error_throughput_pct'] = 100.0 * (agg['throughput'] / ex['throughput'] - 1.0)
        agg['error_sojourn_pct'] = 100.0 * (agg['sojourn'] / ex['sojourn'] - 1.0)
        closed_sweep.append(agg)

    # Определение M*: первое M >= 2, где приращение производительности (M-1 -> M) <= 1% и <= 2%
    for idx, row in enumerate(closed_sweep):
        if idx == 0:
            row['delta_throughput_pct'] = None
        else:
            prev_x = closed_sweep[idx - 1]['throughput']
            row['delta_throughput_pct'] = 100.0 * (row['throughput'] - prev_x) / prev_x
        row['gap_to_lmax_pct'] = 100.0 * (1.0 - row['throughput'] / Lmax)

    M_star_2pct = next(r['M'] for r in closed_sweep[1:] if r['delta_throughput_pct'] <= 2.0)
    M_star_1pct = next(r['M'] for r in closed_sweep[1:] if r['delta_throughput_pct'] <= 1.0)
    M_star = M_star_1pct  # критическое число заявок по строгому критерию 1% (ожидается 8)
    print(f'Найдено M*: {M_star_2pct} (<=2%), {M_star_1pct} (<=1%); используем M*={M_star}', flush=True)

    # --- 3.2. Устранение узкого места (У3) при M = M* ---
    print(f'Этап 3.2: Устранение узкого места У3 при M*={M_star}...', flush=True)
    bn_configs = [
        ('base', 'Исходная ЗСеМО (k₃=1, b₃=14 с)', [2, 1, 1, 1], [4.0, 2.5, 14.0, 5.0]),
        ('faster_b3', 'Способ 1: b₃ = 7 с (ускорение в 2 раза)', [2, 1, 1, 1], [4.0, 2.5, 7.0, 5.0]),
        ('more_k3', 'Способ 2: k₃ = 2 прибора (b₃ = 14 с)', [2, 1, 2, 1], [4.0, 2.5, 14.0, 5.0]),
    ]
    bottleneck_results = []
    for key, label, kk, bb in bn_configs:
        runs = [simulate_closed(kk, bb, laws_exp, M_star, n_cycles, warmup, seed=8100 + r)[0]
                for r in range(repeats)]
        agg = aggregate_runs(runs)
        ex = exact_closed_exp(kk, alphas, bb, M_star)[M_star]
        new_lmax = 1.0 / max(alphas[i] * bb[i] / kk[i] for i in range(4))
        agg.update(dict(
            key=key, label=label, k=kk, b=bb, M=M_star, lmax=new_lmax,
            exact_throughput=ex['throughput'], exact_sojourn=ex['sojourn']
        ))
        bottleneck_results.append(agg)

    # --- 3.3. Преобразование в РСеМО и сравнение с ЗСеМО ---
    print('Этап 3.3: Экспоненциальная РСеМО и сравнение с ЗСеМО...', flush=True)
    # Выбираем интенсивности lam0 = X_ЗСеМО(M) для M = 1..6 (rho3 от 0.37 до 0.962)
    # плюс точки по загрузке узкого места rho3 = 0.80, 0.85, 0.90, 0.95
    open_sweep = []
    for M_eq in [1, 2, 3, 4, 5, 6]:
        lam0 = exact_closed_map[M_eq]['throughput']
        runs = [simulate_open(k, b, laws_exp, lam0, 'M', n_cycles, warmup, seed=9000 + M_eq * 100 + r)[0]
                for r in range(repeats)]
        agg = aggregate_runs(runs)
        ex = exact_open_exp(k, alphas, b, lam0)
        agg.update(dict(
            M_equiv=M_eq, lam0=lam0, rho3_exact=lam0 * 14.0,
            exact_sojourn=ex['sojourn'], exact_wait=ex['wait'],
            exact_number=ex['number'],
            error_sojourn_pct=100.0 * (agg['sojourn'] / ex['sojourn'] - 1.0),
        ))
        open_sweep.append(agg)

    # Отдельная сетка по загрузке узкого места rho3 = 0.80, 0.85, 0.90, 0.95
    open_high_load = []
    for rho3 in [0.80, 0.85, 0.90, 0.95]:
        lam0 = rho3 / 14.0
        runs = [simulate_open(k, b, laws_exp, lam0, 'M', n_cycles, warmup, seed=9500 + int(rho3 * 100) * 10 + r)[0]
                for r in range(repeats)]
        agg = aggregate_runs(runs)
        ex = exact_open_exp(k, alphas, b, lam0)
        agg.update(dict(
            rho3=rho3, lam0=lam0,
            exact_sojourn=ex['sojourn'], exact_wait=ex['wait'], exact_number=ex['number']
        ))
        open_high_load.append(agg)

    # --- 3.4. ЗСеМО с неэкспоненциальным обслуживанием в У3 (E2, M, H2) по M = 1..12 ---
    print('Этап 3.4: Неэкспоненциальная ЗСеМО (E2, M, H2 в У3) по M = 1..12...', flush=True)
    nonexp_closed = []
    hist_closed = {}
    for law in ['E2', 'M', 'H2']:
        laws_cur = ['M', 'M', law, 'M']
        for M in [1, 2, 3, 4, 5, 6, 8, 10, 12]:
            runs = []
            for r in range(repeats):
                rec = (M == 4 and r == 0)
                res, smp = simulate_closed(k, b, laws_cur, M, n_cycles, warmup,
                                           seed=11000 + M * 100 + r, record_samples=rec)
                runs.append(res)
                if rec:
                    hist_closed[law] = smp
            agg = aggregate_runs(runs)
            agg.update(dict(law=law, M=M))
            nonexp_closed.append(agg)

    # --- 3.5. РСеМО с неэкспоненциальным обслуживанием в У3 и сравнение потоков M vs D ---
    print('Этап 3.5: Неэкспоненциальная РСеМО и влияние входного потока (M vs D)...', flush=True)
    # Сравниваем при M_eq = 3 (rho3 ≈ 0.80) и M_eq = 4 (rho3 ≈ 0.88), где есть соответствующая ЗСеМО
    nonexp_open = []
    hist_open = {}
    for M_eq in [3, 4, 5]:
        for law in ['E2', 'M', 'H2']:
            # Берём фактическую производительность соответствующей ЗСеМО с тем же законом и M!
            c_match = next(r for r in nonexp_closed if r['law'] == law and r['M'] == M_eq)
            lam0 = c_match['throughput']
            laws_cur = ['M', 'M', law, 'M']
            for arr_law in ['M', 'D']:
                if M_eq != 4 and arr_law == 'D':
                    continue  # Для D достаточно подробного сравнения при M_eq=4 (и ниже при едином lam0)
                runs = []
                for r in range(repeats):
                    rec = (M_eq == 4 and arr_law == 'M' and r == 0)
                    res, smp = simulate_open(k, b, laws_cur, lam0, arr_law, n_cycles, warmup,
                                             seed=13000 + M_eq * 100 + r, record_samples=rec)
                    runs.append(res)
                    if rec:
                        hist_open[law] = smp
                agg = aggregate_runs(runs)
                agg.update(dict(
                    M_equiv=M_eq, law=law, arrival_law=arr_law, lam0=lam0,
                    closed_throughput=c_match['throughput'],
                    closed_sojourn=c_match['sojourn'],
                    closed_wait=c_match['wait'],
                ))
                nonexp_open.append(agg)

    # Отдельное чистое сравнение M vs D при ОДИНАКОВОЙ интенсивности lam0 (rho3 = 0.85, lam0 = 0.85/14)
    open_arrival_cmp = []
    lam_fixed = 0.85 / 14.0
    for law in ['E2', 'M', 'H2']:
        laws_cur = ['M', 'M', law, 'M']
        for arr_law in ['M', 'D']:
            runs = [simulate_open(k, b, laws_cur, lam_fixed, arr_law, n_cycles, warmup,
                                  seed=15000 + r)[0] for r in range(repeats)]
            agg = aggregate_runs(runs)
            agg.update(dict(law=law, arrival_law=arr_law, lam0=lam_fixed, rho3=0.85))
            open_arrival_cmp.append(agg)

    # --- Графики Части 2 ---
    print('Построение графиков Части 2...', flush=True)
    plot_part2(closed_sweep, M_star, Lmax, bottleneck_results, open_sweep,
               nonexp_closed, nonexp_open, open_arrival_cmp, hist_closed, hist_open)

    # --- Сохранение JSON и CSV ---
    data = dict(
        variant=VARIANT,
        lmax=Lmax,
        n_cycles=n_cycles,
        warmup=warmup,
        repeats=repeats,
        M_star_2pct=M_star_2pct,
        M_star_1pct=M_star_1pct,
        M_star=M_star,
        closed_sweep=closed_sweep,
        bottleneck=bottleneck_results,
        open_sweep=open_sweep,
        open_high_load=open_high_load,
        nonexp_closed=nonexp_closed,
        nonexp_open=nonexp_open,
        open_arrival_cmp=open_arrival_cmp,
    )
    (OUT / 'part2_data.json').write_text(json.dumps(data, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')

    write_csv('part2_closed_sweep.csv', [
        dict(M=r['M'], throughput=r['throughput'], throughput_ci=r['throughput_ci'],
             exact_throughput=r['exact_throughput'], delta_pct=r['delta_throughput_pct'],
             sojourn=r['sojourn'], exact_sojourn=r['exact_sojourn'], wait=r['wait'],
             u1=r['nodes'][0]['utilization'], u2=r['nodes'][1]['utilization'],
             u3=r['nodes'][2]['utilization'], u4=r['nodes'][3]['utilization'])
        for r in closed_sweep
    ])
    write_csv('part2_bottleneck.csv', [
        dict(key=r['key'], label=r['label'], lmax=r['lmax'],
             throughput=r['throughput'], sojourn=r['sojourn'], wait=r['wait'],
             u1=r['nodes'][0]['utilization'], u2=r['nodes'][1]['utilization'],
             u3=r['nodes'][2]['utilization'], u4=r['nodes'][3]['utilization'])
        for r in bottleneck_results
    ])
    write_csv('part2_open_sweep.csv', [
        dict(M_equiv=r['M_equiv'], lam0=r['lam0'], rho3=r['rho3_exact'],
             sojourn=r['sojourn'], exact_sojourn=r['exact_sojourn'],
             wait=r['wait'], exact_wait=r['exact_wait'], number=r['number'])
        for r in open_sweep
    ])
    write_csv('part2_nonexp_closed.csv', [
        dict(law=r['law'], M=r['M'], throughput=r['throughput'], sojourn=r['sojourn'],
             wait=r['wait'], sojourn_cv=r['sojourn_cv'], wait_cv=r['wait_cv'],
             u3_util=r['nodes'][2]['utilization'], u3_wait=r['nodes'][2]['wait'])
        for r in nonexp_closed
    ])
    write_csv('part2_nonexp_open.csv', [
        dict(law=r['law'], arrival_law=r['arrival_law'], lam0=r['lam0'],
             sojourn=r['sojourn'], wait=r['wait'], sojourn_cv=r['sojourn_cv'],
             wait_cv=r['wait_cv'], number=r['number'],
             u3_wait=r['nodes'][2]['wait'], u3_sojourn=r['nodes'][2]['sojourn'])
        for r in open_arrival_cmp
    ])
    print('Часть 2 успешно рассчитана и сохранена.', flush=True)


def plot_part2(closed_sweep, M_star, Lmax, bottleneck_results, open_sweep,
               nonexp_closed, nonexp_open, open_arrival_cmp, hist_closed, hist_open):
    plt.rcParams.update({'font.family': 'DejaVu Sans', 'font.size': 9.5,
                         'axes.spines.top': False, 'axes.spines.right': False})

    def save(fig, name):
        fig.tight_layout()
        fig.savefig(OUT / f'{name}.svg', bbox_inches='tight')
        fig.savefig(OUT / f'{name}.png', dpi=160, bbox_inches='tight')
        plt.close(fig)

    # 1. ЗСеМО: производительность, время пребывания/ожидания и загрузки узлов от M
    Ms = [r['M'] for r in closed_sweep]
    fig, axs = plt.subplots(1, 3, figsize=(12.6, 3.6))
    axs[0].errorbar(Ms, [r['throughput'] for r in closed_sweep],
                    yerr=[r['throughput_ci'] for r in closed_sweep],
                    fmt='o-', ms=4, capsize=2, label='Имитация Λ(M)')
    axs[0].plot(Ms, [r['exact_throughput'] for r in closed_sweep], '--', lw=1.2, label='Точный расчёт (Бузен)')
    axs[0].axhline(Lmax, color='crimson', ls=':', lw=1.2, label=f'Λmax = {Lmax:.4f} с⁻¹')
    axs[0].axvline(M_star, color='gray', ls='--', lw=1.0, label=f'M* = {M_star}')
    axs[0].set(xlabel='Число заявок M', ylabel='Производительность Λ, с⁻¹', title='Производительность ЗСеМО')
    axs[0].grid(alpha=0.22)
    axs[0].legend(fontsize=7.8)

    axs[1].plot(Ms, [r['sojourn'] for r in closed_sweep], 'o-', ms=4, label='Пребывание T(M)')
    axs[1].plot(Ms, [r['wait'] for r in closed_sweep], 's-', ms=4, label='Ожидание W(M)')
    axs[1].axvline(M_star, color='gray', ls='--', lw=1.0)
    axs[1].set(xlabel='Число заявок M', ylabel='Время, с', title='Временные характеристики')
    axs[1].grid(alpha=0.22)
    axs[1].legend(fontsize=8)

    for idx, lbl in enumerate(['У1 (k=2)', 'У2 (k=1)', 'У3 (узкое место)', 'У4 (k=1)']):
        axs[2].plot(Ms, [r['nodes'][idx]['utilization'] for r in closed_sweep], 'o-', ms=3.5, label=lbl)
    axs[2].axvline(M_star, color='gray', ls='--', lw=1.0)
    axs[2].set(xlabel='Число заявок M', ylabel='Загрузка узла ρᵢ', title='Загрузка узлов ЗСеМО', ylim=(0, 1.05))
    axs[2].grid(alpha=0.22)
    axs[2].legend(fontsize=7.8)
    save(fig, 'net_closed_sweep')

    # 2. Устранение узкого места при M*
    fig, axs = plt.subplots(1, 3, figsize=(12.2, 3.6))
    short_labels = ['Исходная\n(k₃=1, b₃=14)', 'b₃ = 7 с\n(ускорение ×2)', 'k₃ = 2\n(2 прибора)']
    x = np.arange(len(bottleneck_results))
    colors = ['#64748b', '#2563eb', '#16a34a']

    vals_x = [r['throughput'] for r in bottleneck_results]
    bars = axs[0].bar(x, vals_x, color=colors, width=0.55)
    for bar, v in zip(bars, vals_x):
        axs[0].text(bar.get_x() + bar.get_width() / 2, v + 0.002, f'{v:.4f}', ha='center', va='bottom', fontsize=8.5)
    axs[0].set(xticks=x, xticklabels=short_labels, ylabel='Λ, с⁻¹', title='Производительность сети', ylim=(0, max(vals_x) * 1.18))
    axs[0].grid(axis='y', alpha=0.22)

    w = 0.34
    vals_t = [r['sojourn'] for r in bottleneck_results]
    vals_w = [r['wait'] for r in bottleneck_results]
    b1 = axs[1].bar(x - w / 2, vals_t, width=w, label='Пребывание T', color='#2563eb')
    b2 = axs[1].bar(x + w / 2, vals_w, width=w, label='Ожидание W', color='#f59e0b')
    for bar, v in zip(list(b1) + list(b2), vals_t + vals_w):
        axs[1].text(bar.get_x() + bar.get_width() / 2, v + 1.5, f'{v:.1f}', ha='center', va='bottom', fontsize=8)
    axs[1].set(xticks=x, xticklabels=short_labels, ylabel='Время, с', title='Времена в сети', ylim=(0, max(vals_t) * 1.18))
    axs[1].grid(axis='y', alpha=0.22)
    axs[1].legend(fontsize=8)

    # Загрузки узлов до и после
    width = 0.24
    ux = np.arange(4)
    for idx, (r, col, lbl) in enumerate(zip(bottleneck_results, colors, ['Исходная', 'b₃=7 с', 'k₃=2'])):
        axs[2].bar(ux + (idx - 1) * width, [nd['utilization'] for nd in r['nodes']], width=width, color=col, label=lbl)
    axs[2].set(xticks=ux, xticklabels=['У1', 'У2', 'У3', 'У4'], ylabel='Загрузка ρᵢ',
               title='Загрузка узлов при M*=' + str(M_star), ylim=(0, 1.12))
    axs[2].grid(axis='y', alpha=0.22)
    axs[2].legend(fontsize=8)
    save(fig, 'net_bottleneck')

    # 3. Сравнение РСеМО и ЗСеМО при равной производительности lam0 = X_ЗСеМО(M)
    fig, axs = plt.subplots(1, 2, figsize=(11.2, 3.8))
    lams = [r['lam0'] for r in open_sweep]
    c_equiv = [next(c for c in closed_sweep if c['M'] == r['M_equiv']) for r in open_sweep]

    axs[0].plot(lams, [r['sojourn'] for r in open_sweep], 'o-', lw=1.6, label='РСеМО: T (имитация)')
    axs[0].plot(lams, [r['exact_sojourn'] for r in open_sweep], '--', lw=1.1, label='РСеМО: T (Джексон)')
    axs[0].plot(lams, [c['sojourn'] for c in c_equiv], 's-', lw=1.6, label='ЗСеМО: T (при Λ=λ₀)')
    axs[0].axvline(Lmax, color='crimson', ls=':', lw=1.2, label=f'λmax={Lmax:.4f} с⁻¹')
    axs[0].set(xlabel='Интенсивность λ₀ = Λ, с⁻¹', ylabel='Время пребывания T, с',
               title='Время пребывания: РСеМО vs ЗСеМО')
    axs[0].grid(alpha=0.22)
    axs[0].legend(fontsize=8)

    axs[1].plot(lams, [r['number'] for r in open_sweep], 'o-', lw=1.6, label='РСеМО: среднее число заявок L')
    axs[1].plot(lams, [c['M'] for c in c_equiv], 's-', lw=1.6, label='ЗСеМО: число заявок M')
    axs[1].plot(lams, [r['queue'] for r in open_sweep], '^--', lw=1.2, label='РСеМО: суммарная очередь Lq')
    axs[1].plot(lams, [c['queue'] for c in c_equiv], 'v--', lw=1.2, label='ЗСеМО: суммарная очередь Lq')
    axs[1].axvline(Lmax, color='crimson', ls=':', lw=1.2)
    axs[1].set(xlabel='Интенсивность λ₀ = Λ, с⁻¹', ylabel='Среднее число заявок',
               title='Число заявок и очередь в сети')
    axs[1].grid(alpha=0.22)
    axs[1].legend(fontsize=7.8)
    save(fig, 'net_open_vs_closed')

    # 4. Неэкспоненциальная ЗСеМО: влияние закона У3 по числу заявок M
    fig, axs = plt.subplots(1, 3, figsize=(12.6, 3.6))
    for law in ['E2', 'M', 'H2']:
        rr = [r for r in nonexp_closed if r['law'] == law]
        ms = [r['M'] for r in rr]
        axs[0].errorbar(ms, [r['throughput'] for r in rr], yerr=[r['throughput_ci'] for r in rr],
                        marker='o', ms=4, capsize=2, label=LAW_LABELS[law])
        axs[1].plot(ms, [r['sojourn'] for r in rr], 'o-', ms=4, label=LAW_LABELS[law])
        axs[2].plot(ms, [r['nodes'][2]['wait'] for r in rr], 'o-', ms=4, label=LAW_LABELS[law])
    axs[0].axhline(Lmax, color='crimson', ls=':', lw=1.1)
    axs[0].set(xlabel='Число заявок M', ylabel='Λ, с⁻¹', title='Производительность ЗСеМО')
    axs[1].set(xlabel='Число заявок M', ylabel='T сети, с', title='Время пребывания в сети')
    axs[2].set(xlabel='Число заявок M', ylabel='W в У3, с', title='Ожидание в узле У3')
    for ax in axs:
        ax.grid(alpha=0.22)
    axs[0].legend(fontsize=8)
    save(fig, 'net_nonexp_closed')

    # 5. Неэкспоненциальная РСеМО: сравнение с ЗСеМО + влияние входного потока M vs D
    fig, axs = plt.subplots(1, 2, figsize=(11.6, 3.8))
    laws = ['E2', 'M', 'H2']
    x = np.arange(len(laws))
    w = 0.34
    r_m4_open = [next(r for r in nonexp_open if r['M_equiv'] == 4 and r['law'] == l and r['arrival_law'] == 'M') for l in laws]
    r_m4_closed = [next(r for r in nonexp_closed if r['M'] == 4 and r['law'] == l) for l in laws]
    b1 = axs[0].bar(x - w / 2, [r['sojourn'] for r in r_m4_closed], width=w, label='ЗСеМО (M=4)', color='#2563eb')
    b2 = axs[0].bar(x + w / 2, [r['sojourn'] for r in r_m4_open], width=w, label='РСеМО (λ₀=Λ(4), поток M)', color='#ef4444')
    for bar in list(b1) + list(b2):
        h = bar.get_height()
        axs[0].text(bar.get_x() + bar.get_width() / 2, h + 2.5, f'{h:.1f}', ha='center', va='bottom', fontsize=8)
    axs[0].set(xticks=x, xticklabels=[LAW_LABELS[l] for l in laws], ylabel='Время пребывания T, с',
               title='Чувствительность ЗСеМО и РСеМО к КВ в У3',
               ylim=(0, max(r['sojourn'] for r in r_m4_open) * 1.16))
    axs[0].grid(axis='y', alpha=0.22)
    axs[0].legend(fontsize=8)

    r_arr_m = [next(r for r in open_arrival_cmp if r['law'] == l and r['arrival_law'] == 'M') for l in laws]
    r_arr_d = [next(r for r in open_arrival_cmp if r['law'] == l and r['arrival_law'] == 'D') for l in laws]
    b3 = axs[1].bar(x - w / 2, [r['sojourn'] for r in r_arr_m], width=w, label='Поток M (КВ=1)', color='#f97316')
    b4 = axs[1].bar(x + w / 2, [r['sojourn'] for r in r_arr_d], width=w, label='Поток D (КВ=0)', color='#10b981')
    for bar in list(b3) + list(b4):
        h = bar.get_height()
        axs[1].text(bar.get_x() + bar.get_width() / 2, h + 2.5, f'{h:.1f}', ha='center', va='bottom', fontsize=8)
    axs[1].set(xticks=x, xticklabels=[LAW_LABELS[l] for l in laws], ylabel='Время пребывания T, с',
               title='Влияние входного потока в РСеМО (ρ₃=0,85)',
               ylim=(0, max(r['sojourn'] for r in r_arr_m) * 1.16))
    axs[1].grid(axis='y', alpha=0.22)
    axs[1].legend(fontsize=8)
    save(fig, 'net_nonexp_open')

    # 6. Гистограммы времени пребывания в сети и в узле У3 (ЗСеМО M=4 и РСеМО при λ₀=Λ(4))
    fig, axs = plt.subplots(2, 2, figsize=(11.6, 6.2))
    for law in ['E2', 'M', 'H2']:
        for ax, vals, xmax, title in [
            (axs[0, 0], hist_closed[law]['net_t'], 260, 'ЗСеМО (M=4): время пребывания в сети T'),
            (axs[0, 1], hist_closed[law]['u3_t'], 140, 'ЗСеМО (M=4): время пребывания в У3'),
            (axs[1, 0], hist_open[law]['net_t'], 450, 'РСеМО (λ₀=Λ(4)): время пребывания в сети T'),
            (axs[1, 1], hist_open[law]['u3_t'], 300, 'РСеМО (λ₀=Λ(4)): время пребывания в У3'),
        ]:
            v = np.asarray(vals)
            bins = np.linspace(0, xmax, 51)
            step = bins[1] - bins[0]
            ax.hist(v, bins=bins, weights=np.ones(len(v)) / len(v) / step,
                    histtype='step', lw=1.35, label=LAW_LABELS[law])
            ax.set(xlabel='Время, с', ylabel='Плотность, с⁻¹', title=title)
            ax.grid(alpha=0.2)
    axs[0, 0].legend(fontsize=8)
    save(fig, 'net_histograms')


if __name__ == '__main__':
    self_check()
    run_all()

import { useEffect, useRef, useState } from 'react';
import {
  Activity,
  AlarmClock,
  ArrowRight,
  CalendarClock,
  CircleCheck,
  Clock,
  Cpu,
  Eye,
  FileOutput,
  FileSearch,
  FileText,
  Flame,
  Gauge,
  Hourglass,
  KeyRound,
  Layers,
  ListChecks,
  Monitor,
  Moon,
  Network,
  Server,
  ShieldCheck,
  Skull,
  Split,
  Terminal,
  Timer,
  TrendingDown,
  TriangleAlert,
  Users,
} from 'lucide-react';

/* ---------------- данные из результатов парсинга lmstat ---------------- */

const FEATURES = [
  { name: 'VCS', vendor: 'snpslmd', total: 20, inUse: 18 },
  { name: 'Xcelium', vendor: 'cdslmd', total: 15, inUse: 15 },
  { name: 'Calibre', vendor: 'saltd', total: 8, inUse: 5 },
  { name: 'PrimeTime', vendor: 'snpslmd', total: 6, inUse: 6 },
  { name: 'Innovus', vendor: 'cdslmd', total: 12, inUse: 4 },
  { name: 'Virtuoso', vendor: 'cdslmd', total: 5, inUse: 5 },
  { name: 'Questa', vendor: 'saltd', total: 4, inUse: 2 },
  { name: 'DesignCompiler', vendor: 'snpslmd', total: 10, inUse: 10 },
  { name: 'SpyGlass', vendor: 'snpslmd', total: 6, inUse: 3 },
  { name: 'Genus', vendor: 'cdslmd', total: 8, inUse: 8 },
];

const DEAD = [
  { user: 'mironov', host: 'host-pd-05', feature: 'Calibre', start: 'Fri 7/24 16:20', dur: '64ч 40м', dead: true },
  { user: 'lebedev', host: 'host-ver-09', feature: 'VCS', start: 'Fri 7/24 17:30', dur: '63ч 30м', dead: true },
  { user: 'sokolov', host: 'host-ver-10', feature: 'VCS', start: 'Fri 7/24 18:15', dur: '62ч 45м', dead: true },
  { user: 'ilyina', host: 'host-rtl-13', feature: 'DesignCompiler', start: 'Sat 7/25 09:00', dur: '48ч 00м', dead: true },
  { user: 'pavlov', host: 'host-ver-11', feature: 'VCS', start: 'Sat 7/25 11:00', dur: '46ч 00м', dead: true },
  { user: 'vasilieva', host: 'host-rtl-24', feature: 'Genus', start: 'Sun 7/26 10:00', dur: '23ч 00м', dead: false },
];

const PEAK = [
  {
    name: 'DesignCompiler', vendor: 'snpslmd', pool: '10 / 10', dead: 'ilyina · 48 ч',
    act: <><b>lmremove</b> ilyina (+10% пула), TIMEOUT в snpslmd.opt</>,
  },
  {
    name: 'Genus', vendor: 'cdslmd', pool: '8 / 8', dead: 'vasilieva · 23 ч',
    act: <>проверить vasilieva (+12,5%); синтез — ночью</>,
  },
  {
    name: 'Xcelium', vendor: 'cdslmd', pool: '15 / 15', dead: '0 · исчерпан в 08:28',
    act: <>регрессии — на VCS/Questa, ночью; <b>qsub -l license_xcelium=1</b></>,
  },
  {
    name: 'PrimeTime', vendor: 'snpslmd', pool: '6 / 6', dead: '0 · исчерпан в 07:55',
    act: <>резерв под signoff; аудит учётки <b>qwerty</b></>,
  },
  {
    name: 'Virtuoso', vendor: 'cdslmd', pool: '5 / 5', dead: '0 · исчерпан в 08:20',
    act: <>GPU-VDI с автотаймаутом; разделение full/viewer</>,
  },
];

const RECS = [
  {
    icon: Skull, first: true, title: 'Освободить мёртвые сессии',
    text: <>lmremove: 5 сессий &gt;24 ч + проверка vasilieva → <b>+5–6 лицензий</b></>,
  },
  {
    icon: Timer, title: 'TIMEOUT в options-файлах',
    text: <><b>TIMEOUTALL 7200</b> в *.opt вендоров</>,
  },
  {
    icon: Network, title: 'License-aware Scheduling',
    text: <>комплексы license_* в Grid Engine (<b>qsub -l</b>)</>,
  },
  {
    icon: Activity, title: 'Мониторинг и алерты',
    text: <>Prometheus + Grafana; алерт при сессии &gt;12 ч</>,
  },
  {
    icon: Moon, title: 'Нагрузка по времени суток',
    text: <>регрессии и синтез DC/Genus — ночью</>,
  },
  {
    icon: TrendingDown, title: 'Ребаланс бюджета: Innovus 33%',
    text: <>бюджет — в Xcelium, Genus, Virtuoso</>,
  },
  {
    icon: Monitor, title: 'GPU-VDI для GUI',
    text: <>Virtuoso / Calibre с автозакрытием сессий</>,
  },
  {
    icon: ShieldCheck, title: 'Резерв и аудит учёток',
    text: <><b>RESERVE</b> под signoff; проверка qwerty</>,
  },
];

const pct = (f) => Math.round((f.inUse / f.total) * 1000) / 10;

/* ---------------- каркас слайда ---------------- */

function Slide({ no, total, kicker, icon: Icon, children }) {
  return (
    <section className="slide">
      <header className="slide-head">
        <span className="kicker">
          {Icon ? <Icon /> : null}
          {kicker}
        </span>
        <span className="pageno">
          {String(no).padStart(2, '0')} / {String(total).padStart(2, '0')}
        </span>
      </header>
      <div className="slide-body">{children}</div>
      <footer className="slide-foot">
        <span>Практика 2.1 — FlexNet / lmstat</span>
        <span>27000@license-server · 27.07.2026 09:00</span>
      </footer>
    </section>
  );
}

/* ---------------- слайды ---------------- */

function SlideTitle() {
  return (
    <section className="slide hero">
      <div className="hero-kicker">
        Организация современной информационной инфраструктуры предприятия микроэлектроники
      </div>
      <h1 className="hero-title">
        Управление
        <br />
        лицензионным пулом <span className="thin">EDA</span>
      </h1>
      <p className="hero-sub">
        Практика 2.1 — мониторинг пула <strong>FlexNet</strong> по снимку <strong>lmstat</strong>:
        парсинг, «мёртвые» сессии, перегрузка, рекомендации.
      </p>
      <div className="chip-row">
        <span className="chip">
          <Server /> <b>27000@license-server</b>
        </span>
        <span className="chip">
          <CalendarClock /> Mon 27.07.2026 · 09:00
        </span>
        <span className="chip">
          <Terminal /> lmstat_output.txt
        </span>
        <span className="chip">
          <Activity /> 3 vendor-демона: UP
        </span>
      </div>
      <div className="stats-strip">
        <div className="stat">
          <div className="stat-num">10</div>
          <div className="stat-lab">feature в логе</div>
        </div>
        <div className="stat">
          <div className="stat-num">94</div>
          <div className="stat-lab">лицензии выдано</div>
        </div>
        <div className="stat">
          <div className="stat-num amber">80,85%</div>
          <div className="stat-lab">76 занято из 94</div>
        </div>
        <div className="stat">
          <div className="stat-num">18</div>
          <div className="stat-lab">свободно</div>
        </div>
      </div>
    </section>
  );
}

function SlideTask() {
  const vendors = [
    { daemon: 'snpslmd', vendor: 'Synopsys', feats: ['VCS', 'PrimeTime', 'DesignCompiler', 'SpyGlass'] },
    { daemon: 'cdslmd', vendor: 'Cadence', feats: ['Xcelium', 'Innovus', 'Virtuoso', 'Genus'] },
    { daemon: 'saltd', vendor: 'Siemens EDA', feats: ['Calibre', 'Questa'] },
  ];
  const tasks = [
    ['01', 'Ручной анализ', 'загрузка, сессии до понедельника'],
    ['02', 'Парсинг лога', 'total / in_use / available → CSV'],
    ['03', 'Мёртвые сессии', '>24 ч к 09:00 понедельника'],
    ['04', 'Анализ перегрузки', '5 feature на 100%'],
    ['05', 'Рекомендации', 'оптимизация пула'],
  ];
  return (
    <Slide no={2} total={9} kicker="Задача и входные данные" icon={Server}>
      <h2 className="slide-title">Один снимок — вся картина пула</h2>
      <div className="grid-3" style={{ marginBottom: '2.2vh' }}>
        {vendors.map((v) => (
          <div className="panel" key={v.daemon}>
            <div className="vendor-name">{v.daemon}</div>
            <div className="vendor-sub">{v.vendor} · v11.19.6 UP</div>
            <div className="vendor-feats">
              {v.feats.map((f) => (
                <b key={f}>{f}</b>
              )).reduce((acc, el, i) => (i === 0 ? el : [acc, ' · ', el]), null)}
            </div>
          </div>
        ))}
      </div>
      <div className="panel">
        <div className="panel-title">
          <ListChecks /> Пять заданий практики
        </div>
        {tasks.map(([no, t, d]) => (
          <div className="task-row" key={no}>
            <span className="task-no">{no}</span>
            <span className="t">{t}</span>
            <span className="d">{d}</span>
          </div>
        ))}
      </div>
    </Slide>
  );
}

function SlideNumbers() {
  return (
    <Slide no={3} total={9} kicker="Цифры пула" icon={Gauge}>
      <h2 className="slide-title">
        76 из 94 лицензий занято — <span style={{ color: 'var(--amber)' }}>80,85%</span>
      </h2>
      <p className="lead">
        Половина feature исчерпана полностью, <strong>Innovus недогружен до 33%</strong>.
      </p>
      <div className="bars">
        {FEATURES.map((f) => {
          const p = pct(f);
          const cls = p >= 100 ? 'exhausted' : p >= 90 ? 'high' : p < 40 ? 'under' : '';
          return (
            <div className="bar-row" key={f.name}>
              <span className="bar-name">
                {f.name} <span className="v">{f.vendor}</span>
              </span>
              <span className="bar-track">
                <i className={cls} style={{ width: `${p}%` }} />
              </span>
              <span className="bar-val">
                <b>{f.inUse}/{f.total}</b> · {String(p).replace('.', ',')}%
              </span>
            </div>
          );
        })}
      </div>
      <div className="legend">
        <span><i style={{ background: 'var(--amber)' }} />100% — исчерпан</span>
        <span><i style={{ background: 'var(--text)' }} />90% — критично высоко</span>
        <span><i style={{ background: 'var(--faint)' }} />50–62% — умеренно</span>
        <span><i style={{ background: 'var(--green)' }} />33% — недогружен</span>
      </div>
    </Slide>
  );
}

function SlideManual() {
  const full = FEATURES.filter((f) => f.inUse === f.total);
  const free = FEATURES.filter((f) => f.inUse < f.total);
  return (
    <Slide no={4} total={9} kicker="Задание 1 · ручной анализ" icon={FileText}>
      <h2 className="slide-title">Половина пула — на пределе</h2>
      <div className="grid-2">
        <div className="panel">
          <div className="panel-title">
            <Flame /> <span><b>100%</b> · исчерпаны — 5 feature, 44/44</span>
          </div>
          <div className="feat-list">
            {full.map((f) => (
              <div className="feat-line" key={f.name}>
                <span className="n">{f.name} <span className="v">{f.vendor}</span></span>
                <span className="c"><b>{f.inUse}/{f.total}</b> · свободно 0</span>
              </div>
            ))}
          </div>
        </div>
        <div className="panel">
          <div className="panel-title">
            <CircleCheck /> <span>Есть свободные — 5 feature, 32/50 занято</span>
          </div>
          <div className="feat-list">
            {free.map((f) => (
              <div className="feat-line" key={f.name}>
                <span className="n">{f.name} <span className="v">{f.vendor}</span></span>
                <span className="c">свободно <b>{f.total - f.inUse}</b> из {f.total}</span>
              </div>
            ))}
          </div>
        </div>
      </div>
      <p className="lead" style={{ marginTop: '2vh' }}>
        <strong>VCS — 18/20 (90%)</strong>: три лицензии держат сессии с пятницы и субботы.
      </p>
    </Slide>
  );
}

function SlideParser() {
  const steps = [
    { icon: Terminal, no: 'STEP 01', title: 'Читает снимок', text: 'lmstat_output.txt · Mon 7/27 09:00' },
    { icon: FileSearch, no: 'STEP 02', title: 'Парсит блоки', text: 'feature и сессии: user@host, start' },
    { icon: Clock, no: 'STEP 03', title: 'Считает длительность', text: 'start → 09:00 понедельника' },
    { icon: Skull, hot: true, no: 'STEP 04', title: 'Находит мёртвые', text: 'is_dead при >24 ч' },
    { icon: FileOutput, no: 'STEP 05', title: 'Экспортирует', text: 'CSV, summary.json, SVG' },
  ];
  const files = [
    ['results/feature_usage.csv', '10 feature'],
    ['results/sessions.csv', '76 сессий'],
    ['results/dead_sessions.csv', '6 до понедельника'],
    ['results/summary.json', 'агрегаты'],
    ['results/utilization.svg', 'диаграмма'],
  ];
  return (
    <Slide no={5} total={9} kicker="Задания 2–3 · парсинг и мёртвые сессии" icon={Terminal}>
      <h2 className="slide-title">Ручной анализ → воспроизводимый скрипт</h2>
      <div className="pipeline">
        {steps.map((s, i) => (
          <div className={`step${s.hot ? ' hot' : ''}`} key={s.title}>
            <div className="step-no">{s.no}</div>
            <s.icon />
            <h3>{s.title}</h3>
            <p>{s.text}</p>
            {i < steps.length - 1 ? (
              <span className="step-arrow"><ArrowRight /></span>
            ) : null}
          </div>
        ))}
      </div>
      <div className="grid-2" style={{ marginTop: '2.2vh' }}>
        <div className="panel">
          <div className="panel-title">
            <FileOutput /> Выходные файлы · Python 3, stdlib
          </div>
          {files.map(([p, d]) => (
            <div className="out-file" key={p}>
              <FileText />
              <span className="p">{p}</span>
              <span className="d">— {d}</span>
            </div>
          ))}
        </div>
        <div className="term">
          <span className="prompt">$</span> python3 parse_lmstat.py{'\n'}
          <span className="dim">dead &gt;24h: </span><span className="amber">5</span>
          <span className="dim"> · weekend: </span><span className="white">6</span>{'\n'}
          <span className="prompt">$</span> python3 -m unittest -v{'\n'}
          <span className="dim">4 tests — </span><span style={{ color: 'var(--green)' }}>OK</span>
        </div>
      </div>
    </Slide>
  );
}

function SlideDead() {
  return (
    <Slide no={6} total={9} kicker="Задания 1 и 3 · сессии до понедельника" icon={Skull}>
      <h2 className="slide-title">6 сессий стартовали до понедельника</h2>
      <div className="tbl-head tbl-dead">
        <span>Пользователь</span><span>Хост</span><span>Feature</span>
        <span>Старт</span><span>Длительность</span><span>Статус</span>
      </div>
      {DEAD.map((s) => (
        <div className="tbl-row tbl-dead" key={s.user}>
          <span className="u">{s.user}</span>
          <span className="muted">{s.host}</span>
          <span>{s.feature}</span>
          <span className="muted">{s.start}</span>
          <span className={`dur ${s.dead ? 'dead' : 'warn'}`}>{s.dur}</span>
          <span>
            {s.dead
              ? <span className="tag dead">мёртвая &gt;24 ч</span>
              : <span className="tag bad">выходная · 23 ч</span>}
          </span>
        </div>
      ))}
      <div className="banner" style={{ marginTop: '2.4vh', marginBottom: 0 }}>
        <TriangleAlert />
        <span>
          Строго &gt;24 ч — <b>5 сессий</b>. Шестая, <b>vasilieva (Genus)</b>, — 23 ч:
          блокирует 1 из 8 лицензий исчерпанного пула.
        </span>
      </div>
    </Slide>
  );
}

function SlidePeak() {
  return (
    <Slide no={7} total={9} kicker="Задание 4 · анализ перегрузки" icon={Flame}>
      <h2 className="slide-title">Пять инструментов на 100%</h2>
      <div className="banner">
        <Eye />
        <span>
          В <code>lmstat</code> строк <code>QUEUED</code> нет: очередь — в <code>qstat</code>,
          отказы — в debug-логе. При <b>available = 0</b> новая задача ждёт.
        </span>
      </div>
      <div className="tbl-head tbl-peak">
        <span>Feature</span><span>Пул занят</span><span>Мёртвые / выходные</span><span>Первое действие</span>
      </div>
      {PEAK.map((r) => (
        <div className="tbl-row tbl-peak" key={r.name}>
          <span className="u">{r.name}</span>
          <span>
            <b>{r.pool}</b>
            <span className="mini-bar"><i style={{ width: '100%' }} /></span>
          </span>
          <span className="muted">{r.dead}</span>
          <span className="act">{r.act}</span>
        </div>
      ))}
    </Slide>
  );
}

function SlideRecs() {
  return (
    <Slide no={8} total={9} kicker="Задание 5 · рекомендации" icon={ListChecks}>
      <h2 className="slide-title">8 мер — от бесплатной очистки до ребаланса бюджета</h2>
      <div className="recs">
        {RECS.map((r) => (
          <div className={`rec${r.first ? ' first' : ''}`} key={r.title}>
            <r.icon />
            <h3>{r.title}</h3>
            <p>{r.text}</p>
          </div>
        ))}
      </div>
    </Slide>
  );
}

function SlideEnd() {
  const thesis = [
    {
      icon: Split, t: 'Распределение, а не дефицит',
      d: '5 feature на 100%, Innovus — 33%',
    },
    {
      icon: Skull, t: 'Мёртвые сессии — бесплатный резерв',
      d: '5 сессий >24 ч блокируют DesignCompiler и Genus',
    },
    {
      icon: Eye, t: 'Видимость пула в реальном времени',
      d: 'Utilization / Queue / Denial — непрерывно, не одним снимком',
    },
  ];
  return (
    <Slide no={9} total={9} kicker="Вывод" icon={CircleCheck}>
      <p className="big-statement">
        18 лицензий свободны. Проблема — <span className="dim">не дефицит,</span> а{' '}
        <span className="amber">распределение</span> и <span className="amber">мёртвые сессии</span>.
      </p>
      <div style={{ marginTop: '2.6vh' }}>
        {thesis.map((x) => (
          <div className="thesis-row" key={x.t}>
            <x.icon />
            <div>
              <div className="t">{x.t}</div>
              <div className="d">{x.d}</div>
            </div>
          </div>
        ))}
      </div>
      <div className="end-row">
        <span className="end-q">Спасибо — вопросы?</span>
        <code className="cmd">
          <b>$</b> python3 parse_lmstat.py <b>&amp;&amp;</b> python3 -m unittest -v
        </code>
      </div>
    </Slide>
  );
}

/* ---------------- навигация и сборка деки ---------------- */

export default function App() {
  const deckRef = useRef(null);
  const [active, setActive] = useState(0);
  const TOTAL = 9;

  useEffect(() => {
    const deck = deckRef.current;
    const slides = deck.querySelectorAll('.slide');
    const io = new IntersectionObserver(
      (entries) => {
        entries.forEach((e) => {
          if (e.isIntersecting) {
            setActive([...slides].indexOf(e.target));
          }
        });
      },
      { root: deck, threshold: 0.55 },
    );
    slides.forEach((s) => io.observe(s));

    const go = (idx) => {
      const target = Math.max(0, Math.min(TOTAL - 1, idx));
      slides[target].scrollIntoView({ behavior: 'smooth', block: 'start' });
    };
    const onKey = (e) => {
      if (['ArrowDown', 'ArrowRight', 'PageDown', ' '].includes(e.key)) {
        e.preventDefault();
        go(active + 1);
      } else if (['ArrowUp', 'ArrowLeft', 'PageUp'].includes(e.key)) {
        e.preventDefault();
        go(active - 1);
      } else if (e.key === 'Home') {
        go(0);
      } else if (e.key === 'End') {
        go(TOTAL - 1);
      }
    };
    window.addEventListener('keydown', onKey);

    // ?slide=N — мгновенный переход (удобно для скриншотов и PDF-рендера)
    const param = new URLSearchParams(window.location.search).get('slide');
    if (param !== null) {
      const idx = Math.max(0, Math.min(TOTAL - 1, parseInt(param, 10) || 0));
      deck.classList.add('no-snap');
      const jump = () => slides[idx].scrollIntoView({ block: 'start', behavior: 'instant' });
      requestAnimationFrame(jump);
      setTimeout(jump, 350);
      setTimeout(jump, 900);
      if (document.fonts && document.fonts.ready) {
        document.fonts.ready.then(jump);
      }
    }

    return () => {
      io.disconnect();
      window.removeEventListener('keydown', onKey);
    };
  }, [active]);

  return (
    <>
      <div className="progress" style={{ width: `${((active + 1) / TOTAL) * 100}%` }} />
      <main className="deck" ref={deckRef}>
        <SlideTitle />
        <SlideTask />
        <SlideNumbers />
        <SlideManual />
        <SlideParser />
        <SlideDead />
        <SlidePeak />
        <SlideRecs />
        <SlideEnd />
      </main>
      <div className="nav-hint">← → &nbsp;листать</div>
    </>
  );
}

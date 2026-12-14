#set document(
  title: "Практика 2.1. Мониторинг и управление лицензионным пулом FlexNet",
  author: "Тимошкин Роман Вячеславович",
)
#set page(
  paper: "a4",
  margin: (left: 22mm, right: 18mm, top: 18mm, bottom: 18mm),
  footer: context {
    if counter(page).get().first() > 1 {
      align(center, text(size: 10pt, counter(page).display()))
    }
  },
)
#set text(font: "Times New Roman", size: 11pt, lang: "ru")
#set par(justify: true, leading: .48em, spacing: .55em)
#set heading(numbering: "1.1")
#show heading.where(level: 1): it => {
  v(5pt)
  text(size: 13pt, weight: "bold", it)
  v(2pt)
}
#show heading.where(level: 2): it => {
  v(3pt)
  text(size: 11.5pt, weight: "bold", it)
  v(1pt)
}
#show raw.where(block: true): it => block(
  fill: luma(246),
  inset: 7pt,
  radius: 3pt,
  width: 100%,
  stroke: (paint: luma(215), thickness: 0.5pt),
  text(font: "Menlo", size: 8.5pt, it),
)

#let data = json("results/summary.json")
#let totals = data.totals
#let fnum(x, n: 1) = str(calc.round(x, digits: n)).replace(".", ",")
#let status_ru = (
  exhausted: "100% (исчерпан)",
  high: "Высокая (≥80%)",
  moderate: "Умеренная",
  underutilized: "Недогружен (<50%)",
)
#let tab(cols, valign: horizon, ..cells) = {
  set text(size: 9pt)
  set par(leading: .28em, spacing: .28em, justify: false)
  block(
    breakable: false,
    table(
      columns: cols,
      inset: 4pt,
      stroke: 0.45pt + luma(140),
      align: (left, valign),
      fill: (_, y) => if y == 0 { luma(236) } else { none },
      ..cells
    ),
  )
}

// ==================== ТИТУЛЬНЫЙ ЛИСТ ====================
#align(center)[
  Федеральное государственное автономное образовательное учреждение \
  высшего образования

  *«Национальный исследовательский университет ИТМО»*

  Факультет программной инженерии и компьютерной техники
]
#v(26mm)
#align(center)[
  #text(size: 16pt, weight: "bold")[Отчёт \
    по практической работе № 2.1]

  #v(4pt)
  #text(size: 13pt, weight: "bold")[Мониторинг и управление лицензионным пулом EDA \
    на основе анализа вывода FlexNet `lmstat`]

  #v(6pt)
  *Дисциплина «Организация современной информационной инфраструктуры \
    предприятия микроэлектроники»*
]
#v(22mm)
#align(right)[
  Выполнил:

  Тимошкин Роман Вячеславович

  Группа: P3330

  #v(8pt)
  Отчёт принят «\_\_\_» \_\_\_\_\_\_\_\_\_\_ 20\_\_ г.

  Оценка: \_\_\_
]
#v(1fr)
#align(center)[Санкт-Петербург \ 2026]
#pagebreak()

// ==================== ВВЕДЕНИЕ ====================
= Цель работы и исходные данные

Аудит лицензионного пула EDA по снимку FlexNet `lmstat` (`lmstat_output.txt`): ручной анализ, автоматический парсинг на Python, поиск «мёртвых» сессий и рекомендации по оптимизации пула.

- снимок: *#data.snapshot_display* (`Mon 7/27/2026 09:00`), сервер #raw(data.server_address);
- демоны: `snpslmd` (Synopsys), `cdslmd` (Cadence), `saltd` (Siemens EDA), все UP v11.19.6;
- пул: *#totals.feature_count `feature`*, *#totals.issued лицензий*, занято *#totals.in_use* (*#fnum(totals.utilization_pct, n: 2)%*), свободно *#totals.available*.

// ==================== ЗАДАНИЕ 1 ====================
= Задание 1. Ручной анализ лога

+ *Всего `feature` — 10:* `VCS`, `Xcelium`, `Calibre`, `PrimeTime`, `Innovus`, `Virtuoso`, `Questa`, `DesignCompiler`, `SpyGlass`, `Genus`.
+ *На 100% исчерпаны 5 `feature`* (44/44): `Xcelium` (15/15), `PrimeTime` (6/6), `Virtuoso` (5/5), `DesignCompiler` (10/10), `Genus` (8/8).
+ *Свободные лицензии есть у 5 `feature`* (18 свободно): `VCS` — 2 из 20, `Calibre` — 3 из 8, `Innovus` — 8 из 12, `Questa` — 2 из 4, `SpyGlass` — 3 из 6.
+ *Сессий до понедельника — 6:* 3 в пятницу (`Fri 7/24`), 2 в субботу (`Sat 7/25`), 1 в воскресенье (`Sun 7/26`). Перечень — таблица 2.

#tab(
  (auto, auto, auto, auto, auto, auto, auto, auto, 1fr),
  [*Feature*], [*Вендор*], [*Версия*], [*Всего*], [*Занято*], [*Своб.*], [*Загрузка*], [*До Пн*], [*Состояние*],
  ..data.features.map(f => (
    raw(f.feature),
    raw(f.vendor),
    f.version,
    str(f.total),
    str(f.in_use),
    str(f.available),
    fnum(f.utilization_pct, n: 1) + "%",
    str(f.weekend_sessions),
    status_ru.at(f.status),
  )).flatten()
)
#align(center, text(size: 9.5pt)[Таблица 1 — Использование лицензий по всем `feature` на #data.snapshot_display])

// ==================== ЗАДАНИЯ 2 И 3 ====================
= Задания 2 и 3. Парсинг и «мёртвые» сессии

Скрипт `parse_lmstat.py` (Python 3, только стандартная библиотека): читает время снимка из заголовка, парсит блоки `feature` (`total`/`in_use`/`available`, % загрузки) и все 76 сессий, считает длительность относительно `2026-07-27 09:00`, помечает `is_dead` при длительности строго >24 ч и экспортирует `feature_usage.csv`, `sessions.csv`, `dead_sessions.csv`, `summary.json`, `utilization.svg`. Запуск и тесты (`test_parse_lmstat.py`, 4/4 `OK`) проходят без ошибок.

#tab(
  (auto, auto, auto, auto, auto, auto, 1fr),
  [*Пользователь*], [*Хост*], [*Feature*], [*Начало*], [*Длит. (ч:м)*], [*Часы*], [*Классификация*],
  ..data.flagged_sessions.map(s => (
    raw(s.user),
    raw(s.host),
    raw(s.feature),
    s.start_raw,
    s.duration_hm,
    fnum(s.duration_hours, n: 2),
    if s.is_dead { [*Мёртвая (>24 ч)*] } else { [Пограничная (выходной, 23 ч)] },
  )).flatten()
)
#align(center, text(size: 9.5pt)[Таблица 2 — Сессии, начавшиеся до понедельника (6 шт.)])

Строго >24 ч длятся *5 сессий* (46 ч 00 мин — 64 ч 40 мин). Шестая, `vasilieva` (`Genus`, `Sun 7/26 10:00`), длится ровно *23 ч 00 мин* — пограничная; включена в перечень, так как блокирует 1 из 8 лицензий исчерпанного пула `Genus`.

// ==================== ЗАДАНИЕ 4 ====================
= Задание 4. Анализ перегрузки

В снимке строк очереди (`QUEUED`) и отказов (`DENIED`) нет: очередь видна в `qstat` Grid Engine, отказы — в debug-логе FlexNet, поэтому точное число ожидающих задач по одному снимку не определяется. При `available = 0` каждая новая задача встаёт в ожидание.

#tab(
  (auto, auto, auto, 1fr),
  valign: top,
  [*Feature*], [*Пул / исчерпан с*], [*Проблемные сессии*], [*Первое действие*],
  [`Xcelium` \ (`cdslmd`)],
  [15/15 \ с 08:28],
  [0],
  [Регрессии — на `VCS`/`Questa` и в ночное окно; `qsub -l license_xcelium=1`],
  [`DesignCompiler` \ (`snpslmd`)],
  [10/10 \ с 07:40],
  [`ilyina`, 48 ч],
  [`lmremove` сессии `ilyina` (+10% пула); `TIMEOUT` в `snpslmd.opt`],
  [`Genus` \ (`cdslmd`)],
  [8/8 \ с 07:40],
  [`vasilieva`, 23 ч],
  [Проверить `vasilieva` (+12,5% пула); пакетный синтез — ночью],
  [`PrimeTime` \ (`snpslmd`)],
  [6/6 \ с 07:55],
  [0; аудит `qwerty`],
  [Резерв под signoff/tape-out, приоритетная очередь],
  [`Virtuoso` \ (`cdslmd`)],
  [5/5 \ с 08:20],
  [0],
  [GPU-VDI с автотаймаутом; разделение full/viewer-лицензий],
)
#align(center, text(size: 9.5pt)[Таблица 3 — Перегруженные `feature` и первые действия])

Дисбаланс пула: `Innovus` загружен на 33,3% (свободно 8/12), а после освобождения мёртвых сессий загрузка `VCS` снизится с 90% до 75%.

// ==================== ЗАДАНИЕ 5 ====================
= Задание 5. Рекомендации

+ Освободить мёртвые сессии (`lmremove`): 5 сессий >24 ч и проверка `vasilieva` вернут пулу 5–6 лицензий, в т.ч. разблокируют `DesignCompiler` и `Genus`.
+ Настроить `TIMEOUTALL 7200` в `snpslmd.opt`, `cdslmd.opt`, `saltd.opt` — автоматический возврат лицензий после 2 ч простоя.
+ License-aware Scheduling в Grid Engine: комплексы `license_*`, запуск задач (`qsub -l`) только при свободной лицензии.
+ Мониторинг Prometheus + Grafana: `Utilization`/`Queue`/`Denial rate`, алерт при сессии длительностью >12 ч.
+ Пакетные регрессии `Xcelium` и синтез `DesignCompiler`/`Genus` — в ночное окно; утром совместимые задачи — на `VCS` и `Questa`.
+ При продлении перераспределить бюджет с недогруженного `Innovus` (33,3%) на `Xcelium`, `Genus`, `Virtuoso`; для пиков — token/burst-лицензии.
+ Перевести `Virtuoso` и `Calibre` GUI на GPU-VDI (ThinLinc / NICE DCV) с автозакрытием неактивных сессий.
+ `RESERVE` под signoff (`PrimeTime`, `Calibre`) и аудит учётных записей, включая нестандартный логин `qwerty`.

// ==================== ВЫВОД ====================
= Заключение

Скрипт `parse_lmstat.py` обработал 10 `feature` и 76 сессий, выявил 5 «мёртвых» сессий (>24 ч) и 1 пограничную (23 ч). Свободны 18 из 94 лицензий: проблема пула — не общий дефицит, а распределение и мёртвые сессии. Первое действие — очистка и `TIMEOUT`, покупка лицензий — только после анализа `Denial rate` за месяц.

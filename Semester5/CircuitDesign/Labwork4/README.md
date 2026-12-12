# Лабораторная работа № 4. Проектирование системной шины

Система на базе синхронной 32-разрядной системной шины с побайтовой 8-разрядной адресацией,
объединяющая контроллер ведущего устройства (`bus_master`), модуль коммутации (`bus_interconnect`)
и три ведомых устройства на основе вычислительных блоков из
[ЛР № 1](../Labwork1/README.md), [ЛР № 2](../Labwork2/README.md) и [ЛР № 3](../Labwork3/README.md)
(вариант 2) без изменения их внутренней организации.

[Отчёт в PDF](report/ЛР4_Тимошкин_РВ.pdf) содержит структурную схему системы, описание контроллеров
и коммутатора, карту адресного пространства и регистров, временные диаграммы моделирования на 100 МГц
и результаты синтеза и размещения в Quartus Prime 21.1.1 для ПЛИС `EP4CE6F17C8`.

## Структура проекта

| Файл | Назначение |
| --- | --- |
| [`rtl/bus_master.sv`](rtl/bus_master.sv) | Контроллер ведущего устройства (1 незавершённая транзакция, запись за 1 такт, чтение за 2 такта) |
| [`rtl/bus_slave.sv`](rtl/bus_slave.sv) | Универсальный контроллер ведомого устройства (используется во всех трёх обёртках) |
| [`rtl/bus_interconnect.sv`](rtl/bus_interconnect.sv) | Коммутатор: дешифрация `addr[7:5]`, маршрутизация запросов и регистровый мультиплексор `rdata` |
| [`rtl/lab1_wrapper.sv`](rtl/lab1_wrapper.sv) | Обёртка блока ЛР № 1 (`boe_registered`, 8-бит демультиплексор 1→2, `0x00–0x1F`) |
| [`rtl/lab2_wrapper.sv`](rtl/lab2_wrapper.sv) | Обёртка блока ЛР № 2 (`function_multicycle`, $y = a^3 + \lfloor\sqrt{b}\rfloor$, 38 тактов, `0x20–0x3F`) |
| [`rtl/lab3_wrapper.sv`](rtl/lab3_wrapper.sv) | Обёртка блока ЛР № 3 (`function_pipeline`, $y = a^3 + \lfloor\sqrt{b}\rfloor$, 35 стадий, `0x40–0x5F`) |
| [`rtl/top.sv`](rtl/top.sv) | Модуль верхнего уровня системы |
| [`rtl/lab4_board.sv`](rtl/lab4_board.sv) | Обвязка для платы Saylinx (PLL 100 МГц, кнопки K1–K4, 7-сегментный дисплей, LED0–LED3) |
| [`tb/tb_top.sv`](tb/tb_top.sv) | Тестовое окружение системы (100 МГц, 91 проверка, по 12 векторов на каждый Slave) |
| [`tb/tb_lab4_board.sv`](tb/tb_lab4_board.sv) | Тестовое окружение обвязки платы |

## Карта адресного пространства

| Диапазон | Ведомое устройство | Регистры (смещение от базы) |
| --- | --- | --- |
| `0x00–0x1F` | Slave 0 (`lab1_wrapper`) | `+0x00 CTRL`, `+0x04 STATUS`, `+0x08 ARG_D`, `+0x0C ARG_SEL`, `+0x10 RESULT` |
| `0x20–0x3F` | Slave 1 (`lab2_wrapper`) | `+0x00 CTRL`, `+0x04 STATUS`, `+0x08 ARG_A`, `+0x0C ARG_B`, `+0x10 RES_LO`, `+0x14 RES_HI` |
| `0x40–0x5F` | Slave 2 (`lab3_wrapper`) | `+0x00 CTRL`, `+0x04 STATUS`, `+0x08 ARG_A`, `+0x0C ARG_B`, `+0x10 RES_LO`, `+0x14 RES_HI` |
| `0x60–0xFF` | Зарезервировано | Запись игнорируется, чтение возвращает `0x00000000` |

## Симуляция, сборка и отчёт

Из каталога `Labwork4`:

```sh
make test     # моделирование tb_top (91 проверка) и tb_lab4_board в Icarus Verilog
make figures  # генерация SVG-диаграмм report/figures/wave_*.svg из build/top.vcd
make report   # сборка PDF report/ЛР4_Тимошкин_РВ.pdf (требуется Typst)
```

Синтез и размещение в Quartus Prime 21.1.1 (через Docker-образ `raetro/quartus:21.1.1`, из каталога `Semester5/CircuitDesign`):

```sh
docker run --rm --platform linux/amd64 -v "$(pwd):/work" -w /work/Labwork4/quartus \
  raetro/quartus:21.1.1 bash -c 'quartus_sh --flow compile lab4 && quartus_cpf -c output_files/lab4.sof output_files/lab4.rbf'
```

Итоговые показатели на **EP4CE6F17C8**: 3 250 / 6 272 LE (52 %, из них 2 885 LE — система `top`,
`bus_master` + `bus_interconnect` — 80 LE), 2 840 FF (45 %), 154 бит BRAM (2 M9K), 0 DSP, 1 PLL,
**Fmax = 120,54 МГц** (Slow 85 °C), Setup Slack = +1,704 нс при 100 МГц.

## Запуск на плате Saylinx

Загрузка прошивки в SRAM платы:

```sh
openFPGALoader -c usb-blaster --detect
openFPGALoader -c usb-blaster --write-sram quartus/output_files/lab4.rbf
```

Либо через **Quartus Programmer** файлом `quartus/output_files/lab4.sof`.

### Управление кнопками и индикация

| Элемент | Назначение |
| --- | --- |
| **K1** (`RST_N`) | Сброс системы (Slave 0, вектор 0, режим выбора) |
| **K2** (`KEY2_N`) | В режиме выбора: переключить ведомое устройство (`S0` → `S1` → `S2`). В режиме результата ЛР2/ЛР3: переключить `RES_LO` ↔ `RES_HI` |
| **K3** (`KEY3_N`) | В режиме выбора: переключить тестовый вектор (8 векторов: `0..7`) |
| **K4** (`KEY4_N`) | Запустить полный цикл обмена по системной шине (`WR ARG` → `WR START` → `RD STATUS` → `RD RES`) и показать результат / вернуться к выбору |
| **LED0 / LED1 / LED2** | Активное ведомое устройство: ЛР № 1 / ЛР № 2 / ЛР № 3 |
| **LED3** | Горит в режиме отображения результата |
| **Дисплей DP1 + DP2** | Входные аргументы (`dd. s` для ЛР1 или `aaaa.bbbb` для ЛР2/ЛР3) или считанный по шине результат |

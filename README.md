# Izhikevich SNN (Cyclone V 5CGXFC7C7F23C8)

SNN на нейронах Ижикевича с R-STDP. Этап 1: логика нейрона.

## Модель

    v' = 0.04 v^2 + 5 v + 140 - u + I
    u' = a (b v - u)
    v >= 30 мВ:  v <- c,  u <- u + d

Явный метод Эйлера, шаг `dt = 2^-DT_SHIFT` мс (по умолчанию `DT_SHIFT = 1`, 0.5 мс).
Нелинейный член считается как `(0.2 v)^2`, умножение на `dt` реализовано сдвигом.

## Форматы с фиксированной точкой

| Величина         | Разрядность | Формат | Диапазон |
|------------------|-------------|--------|----------|
| v, u, I, c, d    | 26 бит      | Q9.16  | ±512     |
| a, b             | 18 бит      | Q1.16  | ±2       |
| 0.2·v (внутр.)   | 26 бит      | Q7.18  |          |
| b·v − u (внутр.) | 27 бит      | Q11.15 |          |

Результаты v и u насыщаются, округление — к ближайшему.

## Структура

| Файл                 | Назначение |
|----------------------|------------|
| `rtl/izh_pkg.sv`     | форматы, типы, константы |
| `rtl/izh_core.sv`    | конвейерное ядро обновления нейрона: 1 нейрон/такт, латентность 7 тактов, 4 DSP |
| `rtl/izh_array.sv`   | N нейронов с разделением времени на одном ядре: состояние и параметры в M10K, порт конфигурации, интерфейс чтения входного тока |
| `rtl/sdp_ram.sv`     | простая двухпортовая RAM |
| `rtl/xorshift32.sv`  | ГПСЧ |
| `rtl/SNN.sv`         | демонстрационный top: 256 несвязанных нейронов (≈80 % RS-подобных, ≈20 % FS/LTS-подобных, как в Izhikevich 2003) с шумовым таламическим током, шаг по таймеру |
| `tb/izh_ref_pkg.sv`  | битово-точная и вещественная эталонные модели |
| `tb/tb_izh_core.sv`  | RS, IB, CH, FS, LTS, TC, RZ: побитовое сравнение RTL с эталоном и сравнение с float-моделью |
| `tb/tb_izh_array.sv` | 100 нейронов, случайный ток, насыщение, протокол step/busy/done, игнорирование cfg во время шага |
| `tb/tb_snn.sv`       | проверка top-уровня: инициализация параметров и активность |

## Интерфейс `izh_array`

* `cfg_we/cfg_addr/cfg_param/cfg_v/cfg_u` — запись параметров и начального состояния (только когда `busy = 0`).
* `step` — запуск шага, `busy` — шаг идёт, `done` — импульс по окончании. Шаг занимает `N + 9` тактов.
* `cur_re/cur_addr` → `cur_data` через 1 такт — ток нейрона `cur_addr`.
* `nrn_valid/nrn_idx/nrn_spike/nrn_v/nrn_u` — новое состояние каждого нейрона по порядку индексов.

## Симуляция (Questa FSE)

    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_core
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_array
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_snn
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_core -G "DT_SHIFT=2"
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_core -Gui
    python scripts\plot_core.py sim\core_trace.csv sim\core_trace.png
    python scripts\plot_raster.py sim\snn_raster.csv sim\snn_raster.png

## Синтез (Quartus Prime Lite)

    quartus_sh --flow compile SNN

Тактовая частота задаётся в `constr/SNN.sdc` (50 МГц). Назначения пинов не заданы.

## План

1. Логика нейрона — готово.
2. Синапсы и R-STDP (следы пре/пост-спайков, eligibility trace, модуляция наградой).
3. Задача управления.

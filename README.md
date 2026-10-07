# Izhikevich SNN (Cyclone V 5CGXFC7C7F23C8)

SNN на нейронах Ижикевича с R-STDP.
Этап 1 (логика нейрона) и этап 2 (синапсы и обучение R-STDP) готовы. Этап 3 — управление cart-pole.

## Модель нейрона

    v' = 0.04 v^2 + 5 v + 140 - u + I
    u' = a (b v - u)
    v >= 30 мВ:  v <- c,  u <- u + d

Явный метод Эйлера, шаг `dt = 2^-DT_SHIFT` мс (по умолчанию `DT_SHIFT = 1`, 0.5 мс).
Нелинейный член считается как `(0.2 v)^2`, умножение на `dt` реализовано сдвигом.

## Синапсы и R-STDP

Ток на шаге `t+1`: `I_j = sum_i w_ij s_i(t) + I_ext_j` (мгновенные синапсы, задержка 1 шаг).

Обучение по схеме Izhikevich 2007 («Solving the distal reward problem»):

    x_i <- x_i e^(-dt/tau+) + A+ s_i              след пресинаптических спайков
    y_j <- y_j e^(-dt/tau-) + A- s_j              след постсинаптических спайков
    c_ij <- c_ij + s_j x_i - s_i y_j              STDP -> eligibility trace, каждый шаг
    d <- d e^(-dt/tau_d) + reward                 дофамин, в начале каждого шага

Раз в окно из `M = 2^UPD_LOG2` шагов (по умолчанию 16 шагов = 8 мс):

    c_ij <- c_ij e^(-M dt/tau_c)
    w_ij <- clip(w_ij + 2^-ETA_SHIFT c_ij sum_окна(d), 0, W_MAX)

Окно нужно для точности в фиксированной точке. При поэлементном затухании с τ_c = 2000 шагов
убыль за шаг составляет доли младшего разряда, и ошибка усечения накапливается: −15 % амплитуды за 1 с.
С окном ошибка ≈1 %. Для τ_c = 1 с и τ_d = 200 мс окно в 8 мс на динамику не влияет;
при `UPD_LOG2 = 0` обновление идёт каждый шаг.

Изменяются только синапсы с флагом `plastic`, их вес ограничен диапазоном `[0, W_MAX]`.
Остальные синапсы (в том числе тормозящие, `w < 0`) фиксированы.
Отсутствующий синапс — `w = 0`, `plastic = 0`.

Параметры `izh_net` по умолчанию: `A_PLUS = 1.0`, `A_MINUS = 1.5`, `TAU_PLUS = TAU_MINUS = 20` мс,
`TAU_C = 1000` мс, `TAU_DA = 200` мс, `ETA_SHIFT = 11`, `W_MAX = 4.0`, `UPD_LOG2 = 4`.

## Форматы с фиксированной точкой

| Величина             | Разрядность | Формат | Диапазон |
|----------------------|-------------|--------|----------|
| v, u, I, c, d        | 26 бит      | Q9.16  | ±512     |
| a, b                 | 18 бит      | Q1.16  | ±2       |
| вес w                | 21 бит      | Q4.16  | ±16      |
| eligibility c, x, y  | 18 бит      | Q3.14  | ±8       |
| дофамин d            | 18 бит      | Q1.16  | ±2       |
| коэффициенты затухания | 18 бит    | Q0.17  |          |

Затухание следов и c округляется к нулю, поэтому нет «мёртвой зоны».
Δw округляется к ближайшему, v/u/c/d/I насыщаются.

## Архитектура `izh_net`

Шаг сети состоит из двух фаз:

1. **Нейроны.** `izh_array` обновляет N нейронов по одному за такт; ток = накопленный синаптический + внешний.
   По выходному потоку обновляются следы x, y и бит спайка.
2. **Синапсы.** Плотная матрица N×N хранится в `LANES` банках M10K. Слово синапса — 40 бит: `{plastic, w, c}`.
   За такт обрабатывается `LANES` синапсов одного постсинаптического нейрона.
   Для каждого синапса считается вклад в ток (дерево сумматоров), новые c и w, после чего слово записывается обратно.

Длительность шага ≈ `N·N/LANES + N + 30` тактов. Для N=256 и LANES=16 это 4374 такта, 87 мкс при 50 МГц
(при шаге модели 0.5 мс и тактовой частоте 50 МГц на шаг отводится 25000 тактов).

После сброса сеть ≈ `N·N/LANES` тактов очищает память (`busy = 1`).

## Интерфейс `izh_net`

* `cfg_we/cfg_addr/cfg_param/cfg_v/cfg_u` — параметры и начальное состояние нейрона.
* `syn_we/syn_pre/syn_post/syn_w/syn_plastic` — запись синапса (c сбрасывается в 0).
* `da_we/da_val` — добавить награду (накапливается до начала следующего шага), `da_level` — текущий уровень d.
* `step/busy/done` — запуск шага. Конфигурация принимается только при `busy = 0`.
* `ext_re/ext_addr` → `ext_data` через 1 такт — внешний ток нейрона.
* `nrn_valid/nrn_idx/nrn_spike/nrn_v/nrn_u` — новое состояние нейронов.

## Структура

| Файл                   | Назначение |
|------------------------|------------|
| `rtl/izh_pkg.sv`       | форматы, типы, константы, `decay_k` |
| `rtl/izh_core.sv`      | конвейерное ядро нейрона: 1 нейрон/такт, латентность 7, 4 DSP |
| `rtl/izh_array.sv`     | N нейронов на одном ядре |
| `rtl/izh_net.sv`       | сеть: нейроны + матрица синапсов + R-STDP |
| `rtl/sdp_ram.sv`       | простая двухпортовая RAM |
| `rtl/xorshift32.sv`    | ГПСЧ |
| `rtl/SNN.sv`           | демо-top: 256 нейронов (204 возб./52 торм.), ≈25 % связей, шумовой ток, награда за спайки нейрона 0 |
| `tb/izh_ref_pkg.sv`    | эталонные модели: нейрон (битово-точная и float), вся сеть (`net_model`, битово-точная) |
| `tb/tb_izh_core.sv`    | 7 типов нейронов: побитовое сравнение и сравнение с float |
| `tb/tb_izh_array.sv`   | массив нейронов: побитовое сравнение, протокол |
| `tb/tb_izh_net.sv`     | случайная сеть с наградой: побитовое сравнение спайков, v, u, x, y, I, d, всех w и c |
| `tb/tb_rstdp.sv`       | функциональная проверка R-STDP: знак и амплитуда STDP, затухание c, отложенная награда |
| `tb/tb_snn.sv`         | проверка top-уровня |

## Симуляция (Questa FSE)

    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_core
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_array
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_net
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_net -G "N=48,LANES=16,UPD_LOG2=3"
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_rstdp
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_snn
    powershell -ExecutionPolicy Bypass -File sim\run.ps1 -Tb tb_izh_core -Gui
    python scripts\plot_core.py sim\core_trace.csv sim\core_trace.png
    python scripts\plot_raster.py sim\snn_raster.csv sim\snn_raster.png
    python scripts\plot_rstdp.py sim\rstdp.csv sim\rstdp.png

`tb_snn` идёт несколько минут, остальные — секунды.

## Синтез (Quartus Prime Lite)

    quartus_sh --flow compile SNN

Тактовая частота задаётся в `constr/SNN.sdc` (50 МГц). Назначения пинов не заданы.

Демо-top (N=256, LANES=16): 3048 ALM (5 %), 342 M10K (50 %), 44 DSP (28 %), Fmax 92 МГц.

## План

1. Логика нейрона — готово.
2. Синапсы и R-STDP — готово.
3. Задача управления cart-pole.

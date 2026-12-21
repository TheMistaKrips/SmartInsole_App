# Smart Insole PC

Десктопная программа для умной стельки (Windows, Tauri 2).

* **Анализ CSV.** Загружаете запись левой и правой стельки, программа адаптивным алгоритмом находит шаги:
  сколько шагов, каденс, баланс Л/П, таблица шагов, график сигнала и порога, карта нагрузки датчиков.
  Точность настраивается: пресеты «Чувствительно / Сбалансировано / Строго», порог, длина серии,
  допуск ритма, каналы и тонкие параметры. Можно загрузить разметку `*_steps.csv` и сравнить.
* **Стелька вживую.** Подключение по **USB-кабелю** (COM-порт, без задержек Bluetooth) или по
  **Bluetooth LE** как запасной вариант. Живой счёт шагов, карта нагрузки, поток кадров/с, задержка,
  запись в CSV. Есть демо без стельки.
* **Датчики.** 7 датчиков, как на стельке команды: 3 в носке, 2 в середине, 2 в пятке. Раскладка
  «датчик → канал CSV» настраивается для каждой ноги, есть мастер «нажми на датчик — программа найдёт канал».

Алгоритм — тот же, что в мобильном приложении и прошивке (`src/core/detector.ts`), на 8 записях команды
результат совпадает с эталоном шаг в шаг (`npm test`).

## Что нужно установить (один раз)

В PowerShell:

```powershell
# 1. Инструменты сборки C++ от Microsoft (нужны компилятору Rust)
winget install Microsoft.VisualStudio.2022.BuildTools --override "--quiet --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"

# 2. Node.js LTS
winget install OpenJS.NodeJS.LTS

# 3. Rust
winget install Rustlang.Rustup
rustup default stable-msvc

# 4. WebView2 (в Windows 10/11 обычно уже есть; команда ничего не сломает)
winget install Microsoft.EdgeWebView2Runtime
```

После установки закройте и снова откройте PowerShell, проверьте: `node -v`, `npm -v`, `cargo -V`.

## Запуск в режиме разработки

```powershell
cd C:\Users\MSI\Desktop\SmartInsole_App\SmartInsole_PC
npm install
npm run tauri dev
```

Первый запуск собирает Rust-часть 3–6 минут, дальше — секунды. Правки в `src/` подхватываются сразу.

## Сборка .exe

```powershell
cd C:\Users\MSI\Desktop\SmartInsole_App\SmartInsole_PC
npm run tauri build
```

Результат:

* `src-tauri\target\release\smart-insole-pc.exe` — сама программа, запускается без установки;
* `src-tauri\target\release\bundle\nsis\Smart Insole PC_1.0.0_x64-setup.exe` — установщик;
* `src-tauri\target\release\bundle\msi\Smart Insole PC_1.0.0_x64_ru-RU.msi` (или `_en-US`) — MSI.

Установщик сам скачает WebView2, если его нет на компьютере.

## Подключение стельки по проводу

1. Кабель с передачей данных → стелька появляется как `COMx` («USB JTAG/serial debug unit»).
2. Экран «Стелька» → «USB-кабель» → выбрать порт (★ — похоже на стельку) → «Подключить».
3. Встать спокойно и нажать «Обнулить датчики».

Чтобы по USB шли данные, в прошивку нужно добавить поток кадров — см. [`firmware-usb/README.md`](firmware-usb/README.md).
Порт не должен быть открыт в другой программе (Arduino IDE, esptool-js, монитор порта).

## Структура

```
src/core/detector.ts   адаптивный детектор шага и шагомер (перенос из мобильного приложения)
src/core/csv.ts        чтение/запись CSV, сравнение с разметкой
src/core/layout.ts     расположение 7 датчиков (по фото стельки) и раскладка каналов
src/core/device.ts     живое подключение: USB, Bluetooth, демо
src/views/*.ts         экраны: анализ, стелька, датчики, справка
src-tauri/src/serial.rs  чтение COM-порта (Rust, crate serialport)
src-tauri/src/ble.rs     Bluetooth LE (Rust, crate btleplug)
public/examples/       пример записи для кнопки «Открыть пример»
```

Другие команды: `npm test` — проверка алгоритма на примере, `npm run check` — проверка типов,
`npm run dev` — только интерфейс в браузере (без подключения стелек).

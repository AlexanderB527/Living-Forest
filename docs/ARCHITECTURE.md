# Android architecture
## Стек и границы
Godot 4.x (конкретную версию установить после проверки), GDScript, UI Control, 3D с OrthographicCamera. Android plugin на Kotlin только при необходимости системных функций. GLB/glTF, Blender или процедурные модели. Проверить официальную документацию для установленных версий перед интеграцией Android. Не применять непроверенные API. Код тестируемых политик без зависимости от Node/UI. 
## Состав
Presentation → Focus/Statistics/Forest controllers → доменные политики → repository/clock interfaces. Forest → Vegetation и Wildlife. Android adapter → alarm/notification/lifecycle/import-export. Sound/Environment не реализовывать и не включать в навигацию. Графический цикл не источник времени.
## Таймер
Состояния idle, focusing, completed, cancelled, resting, rest_finished. Конечный автомат: start → persist session → schedule end notification → deadline → reconcile → transaction → completed. Cancel до дедлайна сохраняет cancelled; при гонке завершение по дедлайну имеет приоритет. Отдых запускается явно. 
Хранить уникальный session_id, planned_ms, wall UTC start/deadline, monotonic anchor и идентификатор загрузки устройства, статус; duration не копить по кадрам. На одной загрузке сравнивать elapsedRealtime, при reboot использовать зафиксированный UTC deadline и валидировать аномалии. При неоднозначной смене часов предпочитать консервативное восстановление без дублирования и не приписывать пользователю произвольные минуты; задокументировать выбранную политику. Не держать рендер в фоне; возобновление пересчитывает статус. Уведомления и точность alarm на Android зависят от версии/разрешений; проверка при Doze, убийстве процесса, отказе разрешений. Не обещать срабатывание после Force Stop: ОС может отменить уведомление, состояние reconcile при запуске. 
## Данные
- FocusSession: id, UTC start/end, zoneId для отчёта, план/успешная длительность, status, species, categoryId (необязательно), rewardIds, rewardPolicyVersion.
- Forest: seed, generatorVersion, bounds/chunks, earnedCount derived, rewardRemainderMs.
- Tree: id, rewardSessionId, species, stable coordinates, variationSeed, plantedUtc, age/growth floor.
- Animal: id, species, seed/position/state и lastSimUtc; при восстановлении ограниченное безопасное пересчитывание.
- Category: id, name, color, archived; старые сессии не ломаются при удалении.
- Settings: durations, dailyGoalMinutes?, notification flags, performance profile.
Версионированное локальное хранилище; выбрать транзакционную SQLite или атомарный файл с temp+flush+replace и recovery, после spike. Сессия, бонусы, остаток и деревья — один коммит; уникальный ключ session_id/ordinal; retry idempotent. Статистика — запрос из истории; без независимых счётчиков. Хранить даты и правила применения часового пояса последовательно.
## Генерация
Детерминированный seed + версия; скрытые чанки, единая диорама, расстояние между объектами, непроходимая вода/скалы, осмысленные поляны. Добавление не регенерирует старые участки, не перемещает деревья. Стабильная камера, auto-fit bounds; при масштабе видимые детали через LOD/MultiMesh. Подлесок процедурный, не учитывается как награда.
## Wildlife
FSM: idle/rest, roam, seek_food, feed, seek_water, drink, flee/chase, shelter; вид ограничивает состояния. Поиск пути по проходимой сетке; дистанции, препятствия, водные/наземные зоны, cooldown преследований. Не симулировать каждую секунду офлайн; при возвращении аналитически пересчитать позиции/таймеры, ограничить шаг и проверить валидность. Максимум активных агентов по профилю производительности. Заселение не зависит от запуска таймера в текущую секунду.
## Резервные копии
Ручной export/import через системный выбор файла без широкой привилегии хранения; JSON/архив с schemaVersion, checksum, метаданными, целостной копией. Проверка размера, схемы, идентификаторов, ссылок, диапазонов и пути; предварительный snapshot; импорт атомарный с подтверждением; при активной сессии отказ до её окончания. Не перезаписывать рабочий лес при ошибке. Проверить обновление APK с одинаковым signing key.
## Ресурсы
Статические меши и батчи, MultiMesh, LOD, ограничение частоты симуляции; на фоне без отрисовки. Измерять FPS, CPU/GPU, память, нагрев и батарею на телефоне. Не фиксировать неподтверждённый SLA.

class_name GameLog
extends RefCounted
## Простий журнал подій, який показується внизу екрана.

const MAX_LINES := 200

static var lines: Array[String] = []
static var version := 0
static var sim_time := 0.0


static func add(message: String) -> void:
    var seconds := int(sim_time)
    lines.append("[color=#8a93a6][%02d:%02d][/color] %s" % [seconds / 60, seconds % 60, message])
    if lines.size() > MAX_LINES:
        lines.remove_at(0)
    version += 1
    print(message)


static func clear() -> void:
    lines.clear()
    version += 1
    sim_time = 0.0

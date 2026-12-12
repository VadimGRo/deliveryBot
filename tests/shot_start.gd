extends "res://tests/sim_test.gd"
## Знімок: на базі з деморейсом — кнопка старту має бути видимою без прокрутки.
func run() -> void:
    main.ui.prepare_demo()
    for i in 6:
        await process_frame
    root.get_texture().get_image().save_png(OS.get_environment("SHOT"))
    var b: Button = main.ui._start_btn
    var r := b.get_global_rect()
    check(r.end.y <= 890.0, "кнопка старту видима без прокрутки (низ на %.0f px з 900)" % r.end.y)

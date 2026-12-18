# test_smoke.gd – ověří, že test runner funguje.
extends "res://tests/test_base.gd"


func test_math() -> void:
	assert_eq(1 + 1, 2)


func test_async() -> void:
	await Engine.get_main_loop().process_frame
	assert_true(true)

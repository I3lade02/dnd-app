# file_picker.gd – výběr a uložení souboru: na počítači FileDialog, na webu <input type=file> + FileReader
# (přes JavaScriptBridge) a stažení přes download_buffer. Soubor se předá jako bajty: done(name, bytes).
class_name FilePicker
extends RefCounted

static var _js_callbacks: Array = []     # JS callbacky musí žít, dokud je prohlížeč nezavolá


static func open(owner: Node, accept: String, filters: PackedStringArray, done: Callable) -> void:
	# accept: např. "image/*,.dd2vtt,.uvtt,.json" (web); filters: ["*.png, *.jpg ; Obrázky"] (počítač).
	if OS.has_feature("web"):
		_open_web(accept, done)
		return
	var d := FileDialog.new()
	d.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.filters = filters
	d.title = "Vyber soubor"
	d.use_native_dialog = true
	d.file_selected.connect(func(path: String):
		var bytes := FileAccess.get_file_as_bytes(path)
		d.queue_free()
		done.call(path.get_file(), bytes))
	d.canceled.connect(d.queue_free)
	owner.add_child(d)
	d.popup_centered_ratio(0.7)


static func _open_web(accept: String, done: Callable) -> void:
	JavaScriptBridge.eval("""
		window.__tabletopPick = function (accept, cb) {
			var inp = document.createElement('input');
			inp.type = 'file';
			inp.accept = accept;
			inp.onchange = function () {
				var f = inp.files[0];
				if (!f) { return; }
				var r = new FileReader();
				r.onload = function () {
					var s = r.result;
					cb(f.name, s.substring(s.indexOf(',') + 1));
				};
				r.readAsDataURL(f);
			};
			inp.click();
		};
	""", true)
	var cb := JavaScriptBridge.create_callback(func(args: Array):
		done.call(str(args[0]), Marshalls.base64_to_raw(str(args[1]))))
	_js_callbacks.append(cb)
	if _js_callbacks.size() > 8:
		_js_callbacks.pop_front()
	var win := JavaScriptBridge.get_interface("window")
	win.__tabletopPick(accept, cb)


static func save(owner: Node, file_name: String, bytes: PackedByteArray, mime: String, done: Callable = Callable()) -> void:
	# Uloží bajty: na webu stažením, na počítači dialogem. done(ok, path_or_msg).
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(bytes, file_name, mime)
		if done.is_valid():
			done.call(true, file_name)
		return
	var d := FileDialog.new()
	d.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.current_file = file_name
	d.title = "Uložit soubor"
	d.use_native_dialog = true
	d.file_selected.connect(func(path: String):
		var f := FileAccess.open(path, FileAccess.WRITE)
		var ok := f != null
		if ok:
			f.store_buffer(bytes)
			f.close()
		d.queue_free()
		if done.is_valid():
			done.call(ok, path if ok else "Soubor nejde zapsat."))
	d.canceled.connect(d.queue_free)
	owner.add_child(d)
	d.popup_centered_ratio(0.7)

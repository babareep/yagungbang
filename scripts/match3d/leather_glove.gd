extends RefCounted
## Shared palm, finger fan and hinged H-web. Dimensions in millimetres.
const HIDE := Color("a16a39")
const BINDING := Color("493021")
const EDGE := Color("d69957")
static var parts: Array[ArrayMesh] = []
var vertex_count := 0
var st := SurfaceTool.new()

func build() -> void:
	if not parts.is_empty():
		return
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# A concave pocket with a dark heel and raised padded rails.
	_strip(Vector3(0,-92,-8),Vector3(8,76,-13),89,19,HIDE,-13,0.45)
	_strip(Vector3(-84,-65,3),Vector3(85,-64,4),29,24,HIDE,-12)
	_strip(Vector3(-69,-61,-33),Vector3(70,-61,-32),19,9,BINDING,-6)
	_strip(Vector3(-29,-61,-44),Vector3(29,-61,-44),12,3,EDGE)
	for i in 8:
		var x := i*19.0 - 66
		_strip(Vector3(x-5,-86,14),Vector3(x+5,-56,23),4,4,BINDING)
	for side in [-1,1]:
		_strip(Vector3(side*58,-80,2),Vector3(side*77,53,4),23,22,HIDE)
		_strip(Vector3(side*68,-76,21),Vector3(side*84,42,24),4,4,EDGE)
	_finish()
	for i in 4:
		var a := Vector3(-25+29*i,-19,-37)
		var b := Vector3(-37+43*i, [154,166,151,122][i],43)
		_strip(a,b,25,22,HIDE,-24)
		_strip(a+Vector3(13,8,-16),b+Vector3(13,-6,-14),3,3,EDGE,-24)
		for j in 3:
			var t := .51 + .135*j
			var seam := a.lerp(b,t)+Vector3(-10,0,21-24*sin(PI*t))
			_strip(seam-Vector3(0,7,2),seam+Vector3(0,7,2),2.8,3,BINDING)
		if i<3:
			for d in [-1,1]:
				var start := b+Vector3(1,-25+10*d,9)
				var end := b+Vector3(40,-25-10*d+(10 if i==0 else -18),9)
				_strip(start,end,5,5,BINDING)
	_finish()
	_strip(Vector3(19,-26,-6),Vector3(-57,185,47),34,24,HIDE,-15)
	_strip(Vector3(-6,-12,-14),Vector3(-75,175,35),5,5,EDGE,-15)
	for h in [113,163,199]:
		_strip(Vector3(-50,h,20),Vector3(49,h+14,15),13,8,BINDING)
		_strip(Vector3(-48,h+6,27),Vector3(48,h+20,22),3,3,EDGE)
	for i in 8:
		var edge := Vector3(-46+i*12,199+i*1.7,28)
		_strip(edge-Vector3(4,10,0),edge+Vector3(4,10,0),4,4,BINDING)
	for x in [-18,17]:
		_strip(Vector3(x,91,13),Vector3(x,210,21),12,7,HIDE)
	_finish()

func _finish() -> void:
	vertex_count = 0
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = .72
	st.set_material(mat)
	parts.append(st.commit())
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

func _strip(a: Vector3,b: Vector3,w: float,h: float,color: Color,bow := 0.0,cup := 0.0) -> void:
	var axis := (b-a).normalized()
	var across := axis.cross(Vector3.BACK).normalized()
	var normal := across.cross(axis)
	var base := vertex_count
	var steps := 16 if w>15 else 8
	for t: float in [0.0,.035,.105,.32,.58,.82,.945,1.0]:
		var radius := sqrt(clampf(minf(t,1-t)*10,0.001,1))
		var center := a.lerp(b,t)+Vector3.BACK*bow*sin(PI*t)
		for i in steps:
			var angle := TAU*i/steps
			var x := cos(angle)
			var point := center + radius*(across*w*x + normal*h*sin(angle)+Vector3.BACK*cup*w*x*x)
			st.set_color(color.darkened(cup*(1-x*x)*.57).srgb_to_linear())
			st.add_vertex(point*.001)
			vertex_count += 1
		if t>0:
			for i in steps:
				var j := (i+1)%steps
				for k in [i,j,i+steps,j,j+steps,i+steps]:
					st.add_index(base+k)
			base += steps

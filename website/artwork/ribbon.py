import argparse
import bpy
import sys
from math import cos, sin, pi, radians
from pathlib import Path
from mathutils import Vector

options = argparse.ArgumentParser()
options.add_argument("--width", type=int, default=2240)
options.add_argument("--samples", type=int, default=42)
options.add_argument("--out", default="tmp/ribbon.png")
args = options.parse_args(sys.argv[sys.argv.index("--") + 1:])
root = Path(__file__).resolve().parents[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.render.engine = "CYCLES"
scene.cycles.samples = args.samples
scene.cycles.max_bounces = 4
scene.cycles.diffuse_bounces = 2
scene.cycles.glossy_bounces = 2
scene.cycles.use_denoising = True
scene.cycles.sample_clamp_indirect = 4
scene.render.filter_size = 1.15
scene.render.film_transparent = True
scene.render.resolution_percentage = 100
scene.render.resolution_x = args.width
scene.render.resolution_y = args.width
scene.render.image_settings.file_format = "PNG"
scene.render.image_settings.color_mode = "RGBA"
scene.view_settings.view_transform = "Standard"
scene.world = bpy.data.worlds.new("Atrium")
scene.world.color = (.109,.12,.19)

def add_object(data, position):
    obj = bpy.data.objects.new(data.name, data)
    scene.collection.objects.link(obj)
    obj.location = position
    return obj

camera = bpy.data.cameras.new("Front")
camera.type = "ORTHO"
camera.ortho_scale = 3.2
scene.camera = add_object(camera, (0,0,9))

def softbox(name, position, size, color, energy):
    panel = bpy.data.lights.new(name, "AREA")
    panel.shape = "RECTANGLE"
    panel.size, panel.size_y = size
    panel.color = color
    panel.energy = energy
    light = add_object(panel, position)
    light.rotation_euler = (-light.location).to_track_quat("-Z", "Y").to_euler()

softbox("Skylight", (-2.5, 3.4, 3.2), (3.4, 1.5), (1,.94,.86), 249)
softbox("Right", (3,1.3,1.64), (.56, 4), (.68,.83,1), 95)
softbox("Upper edge", (1.2,3.8,-1.8), (2.9,.7), (1,.74,.58), 239)
softbox("Lower edge", (-2,-3, .15), (3.7,1), (.6,.52,1), 126)

def enamel(name, color):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    shader = material.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*color, 1)
    shader.inputs["Roughness"].default_value = .31
    shader.inputs["Metallic"].default_value = .19
    shader.inputs["Coat Weight"].default_value = .25
    shader.inputs["Coat Roughness"].default_value = .16
    return material

knots = [
    (-2.67,-2.26,-1.18,30),(-2.07,-1.86,-.87,18),(-1.27,-1.38,-.79,18),
    (-.71,-.81,-.68,49),(-.49,-.13,-.54,87),
    (-.27,.62,-.42,129),(.28,.92,-.22,162),
    (.78,.68,-.08,192),(.96,.11,.08,223),
    (.64,-.47,.29,274),(-.02,-.75,.41,322),
    (-.58,-.54,.56,348),(-.63,-.13,.68,382),
    (-.08,.12,.79,416),(.77,-.03,.86,482),
    (1.45,-.66,.92,531),(2.02,-.91,1,549),(2.59,-1.1,1.17,580)
]
points = [Vector((x,y,z,radians(angle))) for x,y,z,angle in knots]

def interpolate(i,u):
    a,b,c,d = points[i-1:i+3]
    return (2*b+(c-a)*u+(2*a-5*b+4*c-d)*u*u+(3*b-a-3*c+d)*u*u*u)*.5

def frames():
    for index in range(1,len(points)-2):
        for tick in range(44):
            u = tick / 44
            p = interpolate(index,u)
            tangent = (interpolate(index,u+.001)-interpolate(index,u-.001)).xyz.normalized()
            width = Vector((-tangent.y,tangent.x,0)).normalized()
            width = width*cos(p.w) + tangent.cross(width)*sin(p.w)
            yield p.xyz,width,tangent.cross(width)

palette = [
    ("Marigold",(1,.61,.006)), ("Tangerine",(1,.131,.004)),
    ("Poppy",(.94,.018,.116)),("Orchid",(.69,.023,.47)),
    ("Iris",(.245,.07,.87)),("Blue",(.012,.192,.875))
]
spine = list(frames())
pitch = .121
thickness = .059
radius = .017
section = []
for i in range(4):
    x = (.49*pitch-radius) * (1 if i in (0,3) else -1)
    y = (thickness*.5-radius) * (1 if i in (0,1) else -1)
    for j in range(6):
        angle = pi/2*(i+j/5)
        section.append((x+radius*cos(angle),y+radius*sin(angle)))

for band, (name, color) in enumerate(palette):
    offset = pitch * (band-(len(palette)-1)/2)
    vertices = [p+x*(offset+u)+y*v for p,x,y in spine for u,v in section]
    count = len(section)
    faces = []
    for row in range(len(spine)-1):
        for col in range(count):
            a = row*count+col
            b = row*count+(col+1)%count
            faces.append((a,b,b+count,a+count))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices,[],faces)
    mesh.materials.append(enamel(name,color))
    for poly in mesh.polygons:
        poly.use_smooth = True
    add_object(mesh,(0,0,0))

scene.render.filepath = str(root / args.out)
bpy.ops.render.render(write_still=True)

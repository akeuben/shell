glob = run_command('find', '.', '-name', '*.vala')
sources = glob.stdout().strip().split('\n')  + [
  'style.c'
]

dependencies = [
  dependency('glib-2.0'),
  dependency('gtk4'),
  dependency('libadwaita-1'),
  dependency('gtk4-layer-shell-0'),
  dependency('astal-4-4.0'),
  dependency('astal-apps-0.1'),
  dependency('astal-io-0.1'),
  dependency('astal-battery-0.1'),
  dependency('astal-wireplumber-0.1'),
  dependency('astal-network-0.1'),
  dependency('astal-mpris-0.1'),
  dependency('astal-power-profiles-0.1'),
  dependency('astal-tray-0.1'),
  dependency('astal-wl-0.1'),
  dependency('wayland-client'),
  dependency('astal-bluetooth-0.1'),
  dependency('astal-hyprland-0.1'),
  dependency('libnm'),
  dependency('json-glib-1.0'),
  dependency('gio-unix-2.0'),
  dependency('gee-0.8'),
  dependency('yaml-0.1'),
]

# compiling data files into a binary
resource = import('gnome').compile_resources(
  'data',
  files('gresource.xml'),
  source_dir: meson.current_source_dir(),
)

common_lib = library('kappashell-common', [sources, resource], dependencies: dependencies + protocol_deps, install: true, link_args: ['-lm'])

common = declare_dependency(link_with: common_lib, dependencies: dependencies, include_directories: include_directories('.'))

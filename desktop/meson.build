sources = files('main.vala')

dependencies = [common]

# compiling data files into a binary
resource = import('gnome').compile_resources(
  'data',
  files('gresource.xml'),
  source_dir: meson.current_source_dir(),
)

wrapper_config = configuration_data()
wrapper_config.set(
    'SHELL_EXECUTABLE',
    get_option('prefix') / get_option('bindir') / 'kappashell-desktop'
)

foreach name : [
    'kappashell-dialog',
    'kappashell-pinentry',
    'kappashell-askpass',
]
    configure_file(
        input: name + '.in',
        output: name,
        configuration: wrapper_config,
        install: true,
        install_dir: get_option('bindir'),
        install_mode: 'rwxr-xr-x',
    )
endforeach

executable('kappashell-desktop', [sources, resource], dependencies: dependencies, install: true)

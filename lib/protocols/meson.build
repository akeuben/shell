fs = import('fs')

wl_vapi_gen_prog = find_program('wl-vapi-gen', required: false)
if not wl_vapi_gen_prog.found()
  subproject('wl-vapi-gen')
  wl_vapi_gen_prog = find_program('wl-vapi-gen')
endif

wayland_scanner = find_program('wayland-scanner')
wayland_client_dep = dependency('wayland-client')

protocols = ['wlr-foreign-toplevel-management-unstable-v1.xml']

protocol_deps = []

foreach protocol : protocols
  client_header = custom_target(
    fs.name(protocol) + '_header',
    input: protocol,
    output: '@BASENAME@.h',
    command: [wayland_scanner, '-c', 'client-header', '@INPUT@', '@OUTPUT@'],
  )

  code = custom_target(
    fs.name(protocol) + '_code',
    input: protocol,
    output: '@BASENAME@.c',
    command: [wayland_scanner, '-c', 'private-code', '@INPUT@', '@OUTPUT@'],
  )

  vapi = custom_target(
    fs.name(protocol) + '_vapi',
    input: [protocol, client_header],
    output: fs.stem(protocol) + '.vapi',
    command: [
      wl_vapi_gen_prog,
      '--vapi', '@OUTPUT@',
      '--protocol', '@INPUT0@',
      '--cheader', fs.stem(protocol) + '.h',
    ]
  )

  protocol_deps += declare_dependency(
    dependencies: [wayland_client_dep],
    sources: [client_header, code, vapi],
  )
endforeach

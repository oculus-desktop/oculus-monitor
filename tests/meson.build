test_sources = files('runner.vala', 'test_statusbar.vala')


test(
    'monitor-statusbar-test', 
    executable('monitor-statusbar-test', test_sources, [
        meson.project_source_root() / 'src/Widgets/Statusbar/Statusbar.vala',
        meson.project_source_root() / 'src/Resources/ResourcesSerialized.vala',
        meson.project_source_root() / 'src/Utils.vala'
    ],
    project_config,
    dependencies: app_dependencies),
    suite: 'monitor-gui-headless'
)
# The application itself, without its main(), over the processes of the test run. Built only for `meson test`
test_schemas = custom_target('test-schemas',
    input: '../data/com.oculusdesktop.monitor.gschema.xml',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', meson.project_source_root() / 'data'],
    build_by_default: false
)

test(
    'monitor-app-test',
    executable(
        'monitor-app-test',
        'test_app.vala', app_sources, project_config, icons_gresource, css_gresource,
        dependencies: app_dependencies,
        vala_args: ['--define', 'TESTS'],
        build_by_default: false
    ),
    depends: test_schemas,
    env: [
        'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
        'GSETTINGS_BACKEND=memory',
        'DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent',
        'LANGUAGE=C'
    ],
    timeout: 120,
    suite: 'monitor-gui-headless'
)

# Live Chart (https://github.com/elementary/live-chart) at 1cdb953dd6313d5102e441c65be8e35c3e12cc32, MIT, see LICENSE.
# Only Monitor uses it, so its sources are kept here and linked statically: src/ is upstream's, the meson files are
# reduced to what that takes (no shared library, tests, examples or docs).
project('livechart-2', ['vala', 'c'], version: '2.0.0')

deps = [
    dependency('gtk4', version: '>= 4.0'),
    dependency('gee-0.8'),
    meson.get_compiler('c').find_library('m', required: true),
]

vala_args = ['--target-glib=2.50']

subdir('src')

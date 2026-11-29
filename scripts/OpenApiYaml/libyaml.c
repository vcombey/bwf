#include <dlfcn.h>
#if __has_include(<yaml.h>)
#include <yaml.h>
#elif __has_include("/opt/homebrew/opt/libyaml/include/yaml.h")
#include "/opt/homebrew/opt/libyaml/include/yaml.h"
#elif __has_include("/usr/local/opt/libyaml/include/yaml.h")
#include "/usr/local/opt/libyaml/include/yaml.h"
#else
#error "Install the libyaml development headers to build the Bwf OpenAPI YAML reader"
#endif

typedef struct {
  int (*initialize)(yaml_parser_t *);
  void (*destroy)(yaml_parser_t *);
  void (*input)(yaml_parser_t *, const unsigned char *, size_t);
  int (*parse)(yaml_parser_t *, yaml_event_t *);
  void (*delete_event)(yaml_event_t *);
} BwfYaml;

static void *bwf_yaml_library(void) {
  const char *override = getenv("BWF_LIBYAML");
  if (override && *override) return dlopen(override, RTLD_NOW | RTLD_LOCAL);
  const char *paths[] = {"libyaml-0.2.dylib", "/opt/homebrew/opt/libyaml/lib/libyaml.dylib",
    "/usr/local/opt/libyaml/lib/libyaml.dylib", "libyaml-0.so.2", "libyaml.so"};
  for (size_t i = 0; i < sizeof(paths) / sizeof(paths[0]); ++i) {
    void *library = dlopen(paths[i], RTLD_NOW | RTLD_LOCAL);
    if (library) return library;
  }
  return NULL;
}

static bool bwf_yaml_symbols(void *lib, BwfYaml *functions) {
#define YAML_SYMBOL(field, name) if (!(*(void **)(&functions->field) = dlsym(lib, #name))) return false
  YAML_SYMBOL(initialize, yaml_parser_initialize);
  YAML_SYMBOL(destroy, yaml_parser_delete);
  YAML_SYMBOL(input, yaml_parser_set_input_string);
  YAML_SYMBOL(parse, yaml_parser_parse);
  YAML_SYMBOL(delete_event, yaml_event_delete);
#undef YAML_SYMBOL
  return true;
}

static Term yaml_string(Env e, const yaml_char_t *bytes, size_t length) {
  return io_str(e, bytes ? (const char *)bytes : "", length);
}

static Term yaml_optional(Env e, const yaml_char_t *bytes) {
  return yaml_string(e, bytes, bytes ? strlen((const char *)bytes) : 0);
}

static Term yaml_node(Env e, const yaml_event_t *event) {
  unsigned kind = event->type;
  const yaml_char_t *value = NULL, *anchor = NULL, *tag = NULL;
  size_t length = 0;
  unsigned style = 0;
  switch (event->type) {
    case YAML_ALIAS_EVENT: anchor = event->data.alias.anchor; break;
    case YAML_SCALAR_EVENT:
      anchor = event->data.scalar.anchor;
      tag = event->data.scalar.tag;
      value = event->data.scalar.value;
      length = event->data.scalar.length;
      style = event->data.scalar.style;
      break;
    case YAML_SEQUENCE_START_EVENT:
      anchor = event->data.sequence_start.anchor; tag = event->data.sequence_start.tag; break;
    case YAML_MAPPING_START_EVENT:
      anchor = event->data.mapping_start.anchor; tag = event->data.mapping_start.tag; break;
    default: break;
  }
  Term fields[] = {kind, (uint32_t)event->start_mark.line + 1, yaml_optional(e, tag),
    yaml_optional(e, anchor), yaml_string(e, value, length), style};
  uint64_t at = heap_alloc(e, cls_fit(6));
  for (int i = 0; i < 6; ++i) e.mem[at + i] = io_seal(e, fields[i], CID(YamlEvent));
  return term_ctr(CID(YamlEvent), at);
}

Term read_run(Env e, Term *fields, IoWork *w) {
  void *library = bwf_yaml_library();
  BwfYaml functions;
  yaml_parser_t parser;
  if (!library) return io_fail(e, 1, "libyaml not found; install libyaml or set BWF_LIBYAML");
  if (!bwf_yaml_symbols(library, &functions) || !functions.initialize(&parser)) {
    dlclose(library);
    return io_fail(e, 1, "Could not initialize libyaml");
  }
  uint64_t length;
  char *text = io_cstr(e, fields[0], &length);
  functions.input(&parser, (const unsigned char *)text, length);
  Term events = term_pak(CID(Nil), 0);
  yaml_event_t event;
  bool done = false;
  while (!done && functions.parse(&parser, &event)) {
    done = event.type == YAML_STREAM_END_EVENT;
    if (!done && event.type != YAML_STREAM_START_EVENT) {
      events = io_node(e, CID(Con), yaml_node(e, &event), events);
    }
    functions.delete_event(&event);
  }
  char message[256];
  if (!done) snprintf(message, sizeof(message), "%s at line %zu, column %zu",
    parser.problem ? parser.problem : "Invalid YAML", parser.problem_mark.line + 1, parser.problem_mark.column + 1);
  functions.destroy(&parser);
  free(text);
  dlclose(library);
  return done ? io_done(e, events) : io_fail(e, 1, message);
}

static void __attribute__((constructor)) bwf_yaml_register(void) {
  io_eff(CID(read), read_run);
}

import Base

type YamlEvent is Data:
  YamlEvent{kind: U32, line: U32, tag: String, anchor: String, value: String, scalar_style: U32}

def read(source: String) -> IO(Result<&1, &1, U32 & String, List<&2, YamlEvent>>):
  import "./libyaml.c"

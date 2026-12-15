import Base

# Standalone sessions have no database schema. BWF specializes this module
# in the build directory when user_id references a UUID key.
def Id() -> Data:
  String

def decode(value: String) -> Id:
  value

def encode(value: Id) -> String:
  value

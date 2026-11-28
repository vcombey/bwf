import Base

type Statement is Data:
  Statement{sql: String, params: List<&2, Maybe<&2, String>>}

# Every batch owns one connection and transaction; parameters never enter SQL text.
def transaction(database: String, statements: List<&2, Statement>) -> IO(Result<&1, &1, U32 & String, List<&2, List<&2, List<&2, Maybe<&2, String>>>>>):
  import "./effs/transaction.c"
  import "./effs/transaction.js"

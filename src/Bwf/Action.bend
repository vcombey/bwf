import Base
import ./ServerLog.bend as Log
import ../../libs/sql/Sql.bend as Sql

type Task<-R: Type, -A: Type> is Type:
  Task{run: IO(Result<&1, &1, R, A>)}

def Task.pure(-R: Type, -A: Type, value: A) -> Task<R, A>:
  Task{do IO<Result<&1, &1, R, A>>: return Done{value}}

def execute(-R: Type, -A: Type, task: Task<R, A>) -> IO(Result<&1, &1, R, A>):
  Task{step} = task
  step

def continue(-R: Type, -A: Type, -B: Type, result: Result<&1, &1, R, A>, next: A -> Task<R, B>) -> IO(Result<&1, &1, R, B>):
  match result:
    case Done{value}: execute(R, B, next(value))
    case Fail{stopped}:
      do IO<Result<&1, &1, R, B>>:
        return Fail{stopped}

def Task.bind(-R: Type, -A: Type, -B: Type, task: Task<R, A>, next: A -> Task<R, B>) -> Task<R, B>:
  Task{do IO<Result<&1, &1, R, B>>:
    value : Result<&1, &1, R, A> <- execute(R, A, task)
    continue(R, A, B, value, next)}

def response(-R: Type, result: Result<&1, &1, R, R>) -> R:
  match result:
    case Done{value}: value
    case Fail{error}: error

def run(-R: Type, task: Task<R, R>) -> IO(R):
  do IO<R>:
    result : Result<&1, &1, R, R> <- execute(R, R, task)
    return response(R, result)

def checked(-R: Type, -A: Data, result: Sql.Outcome(A), failed: R) -> IO(Result<&1, &1, R, A>):
  match result:
    case Done{value}:
      do IO<Result<&1, &1, R, A>>:
        return Done{value}
    case Fail{detail}:
      do IO<Result<&1, &1, R, A>>:
        Log.database_failure(detail, "db.operation_failed")
        return Fail{failed}

def attempt(-R: Type, -A: Data, query: IO(Sql.Outcome(A)), failed: R) -> Task<R, A>:
  Task{do IO<Result<&1, &1, R, A>>:
    result : Sql.Outcome(A) <- query
    checked(R, A, result, failed)}

def found(-R: Type, -A: Data, value: Maybe<&2, A>, missing: R) -> Task<R, A>:
  match value:
    case Some{item}: Task.pure(R, A, item)
    case None{}: Task{do IO<Result<&1, &1, R, A>>: return Fail{missing}}

def require(-R: Type, -A: Data, query: IO(Sql.Outcome(Maybe<&2, A>)), missing: R, failed: R) -> Task<R, A>:
  do Task<R, A>:
    value : Maybe<&2, A> <- attempt(R, Maybe<&2, A>, query, failed)
    found(R, A, value, missing)

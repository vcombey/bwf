import Base
import ../Tooling/Host.bend as Host
import ../Tooling/Hash.bend as Hash
import ../Tooling/Process.bend as Child
import ../Tooling/Project.bend as Project
import ../Tooling/Syntax.bend as Lex
import ../../libs/http/Text.bend as Text

def bit(ok: Bool) -> String:
  Text.choose(String,ok,"1","0")

def compile(+root: String, mode: String, entry: String, out: String, target: String, fresh: Bool, pkg: Bool) -> IO(Unit):
  Child.run([root ++ "/scripts/bwf-compile",root,mode,entry,out,target,bit(fresh),bit(pkg)])

def run_test(+root: String, +entry: String, +out: String, +target: String, +pkg: Bool) -> IO(Unit):
  Lex.select(IO(Unit),String.eq(target,"js"),_ =>
    do IO<Unit>:
      compile(root,"compile",entry,out,target,False{},pkg)
      Child.run(["bun",out]),_ => compile(root,"interpret",entry,"",target,False{},pkg))

def check(+root: String, +entry: String, +pkg: Bool) -> IO(Unit):
  do IO<Unit>:
    app : String <- Project.root(root)
    Lex.select(IO(Unit),String.is_empty(entry) && String.eq(app,root),_ => compile(root,"check","tests/All.bend","","native",False{},pkg),_ => do IO<Unit>: return Unit{})
    compile(root,"check",entry,"","native",False{},pkg)

def artifact(+root: String, +out: String, target: String) -> IO(String):
  Lex.select(IO(String),String.is_empty(out),_ => do IO<String>: return root ++ "/build/app" ++ Text.choose(String,String.eq(target,"js"),".js",""),_ =>
    Lex.select(IO(String),String.starts_with(out,"/"),_ => do IO<String>: return out,_ =>
      do IO<String>:
        cwd : String <- Host.run("pwd",["-P"])
        return String.trim_end(cwd) ++ "/" ++ out))

def assets(+root: String) -> IO(Unit):
  Child.run([root ++ "/scripts/bend-tool","Assets","build",root])

def serve(root: String, +out: String, target: String) -> IO(Unit):
  xs : List<String> = Hash.argv(Text.choose(List<&2,String>,String.eq(target,"js"),["bun",out],[out]))
  Child.exec("sh" <> "-c" <> "cd \"$1\" && shift && exec \"$@\"" <> "bwf-serve" <> root <> xs)

def action(+cmd: String, +root: String, +entry: String, +output: String, +target: String, fresh: Bool, +pkg: Bool) -> IO(Unit):
  do IO<Unit>:
    +app : String <- Project.root(root)
    +out : String <- artifact(app,output,target)
    Lex.select(IO(Unit),String.eq(cmd,"check"),_ => check(root,entry,pkg),_ =>
      Lex.select(IO(Unit),String.eq(cmd,"test"),_ => run_test(root,entry,out,target,pkg),_ =>
        do IO<Unit>:
          assets(root)
          compile(root,"compile",entry,out,target,fresh,pkg)
          Lex.select(IO(Unit),String.eq(cmd,"serve"),_ => serve(app,out,target),_ => do IO<Unit>: return Unit{})))

// Session-local extensions for the pinned Bend compiler. Retain one successful
// generation. Failed checks and failed emission must never replace it.
type Decl = {
  $: "ADT" | "Def", T: object, n: number, g?: number, x?: number, b?: boolean,
  v?: object | null, e?: object, i?: string[], u?: boolean, l?: boolean, c?: { k: string, f: string }[],
};
type Table = Record<string, Decl>;
type Edges = { refs: [string,boolean][], tails: string[], flat: Set<string> | null };
type Book = {
  tlds: Table, ctrs: Record<string, {k: string, f: string}>, order: string[], hols: number,
  tmps: Record<string, Map<string,string>>, instanceOffsets?: Map<string,number>,
  parseModule?: Function, beforeCheck?: Function, onInstance?: Function, onUnfold?: Function,
  onJS?: Function, beforeJS?: Function, onTable?: Function, jsEdges?: Map<string,Edges>, jsLive?: Map<string,number>,
};
type Parser = (book: Book, dir: string, src: string, ns: string, aliases: Record<string,string>) => void;
type Module = { source: string, aliases: string, dir: string, names: string[], declarations: Decl[],
  guards: Map<string,string>, constructors: Map<string,boolean> };

// Parsing resolves aliases, constructor names, template arities and ADT quantities
// against declarations already in scope. Negative lookups matter too.
function shape(d?: Decl) {
  if (!d) return "-";
  return d.$ === "ADT" ? "A" + d.n + "/" + d.g : "D" + d.x + "/" + (d.v === null && !d.b && !d.i);
}

export class Modules {
  constructor(private readonly baseDir: string) {}
  private previous = new Map<string,Module>();
  private next = new Map<string,Module>();
  hits = 0;

  start(parse: Parser): Parser {
    this.next.clear();
    this.hits = 0;
    return (book, dir, source, ns, aliases) => {
      const key = JSON.stringify(aliases);
      const moduleName = ns || (dir.endsWith("/bend2/") || dir === this.baseDir ? "<base>" : "<entry>");
      const old = this.previous.get(moduleName);
      if (old && old.source === source && old.aliases === key &&
          [...old.guards].every(([k,v]) => shape(book.tlds[k]) === v) &&
          [...old.constructors].every(([k,v]) => (k in book.ctrs) === v)) {
        old.names.forEach((k,i) => {
          const d = { ...old.declarations[i] };
          if (d.i) d.i = d.i.map(path => dir + path.slice(old.dir.length));
          book.tlds[k] = d;
          for (const c of d.c ?? []) book.ctrs[c.k] = c;
          book.order.push(k);
        });
        this.next.set(moduleName, old);
        this.hits++;
        return;
      }
      const guards = new Map<string,string>(), constructors = new Map<string,boolean>();
      const begin = book.order.length, holes = book.hols;
      const declared = new Set<string>(), added = new Set<string>();
      const read = (k: string) => {
        if (!declared.has(k) && !guards.has(k)) guards.set(k, shape(book.tlds[k]));
      };
      const ctr = (k: string) => {
        if (!added.has(k)) constructors.set(k, k in book.ctrs);
      };
      const scope = { ...book,
        tlds: new Proxy(book.tlds, {
          get(t,k:string) { read(k); return t[k]; },
          has(t,k:string) { read(k); return k in t; },
          set(t,k:string,v) { declared.add(k); t[k] = v; return true; },
        }),
        ctrs: new Proxy(book.ctrs, {
          get(t,k:string) { ctr(k); return t[k]; },
          has(t,k:string) { ctr(k); return k in t; },
          set(t,k:string,v) { added.add(k); t[k] = v; return true; },
        }),
      };
      parse(scope, dir, source, ns, aliases);
      book.hols = scope.hols;
      // Spans point back at the parser. Avoid retaining the full build through them.
      scope.tlds = Object.create(null);
      scope.ctrs = Object.create(null);
      scope.order = [];
      delete scope.parseModule;
      delete (scope as any).onModule;
      const names = book.order.slice(begin);
      // Filling a law mutates an earlier declaration. Replay it with the parser.
      if (holes === book.hols && new Set(names).size === declared.size && names.every(k => declared.has(k))) {
        this.next.set(moduleName, {source, aliases:key, dir, names, declarations:names.map(k => ({...book.tlds[k]})), guards, constructors});
      }
    };
  }

  commit() {
    this.previous = this.next;
    this.next = new Map();
  }
}

type Instance = { owner: string, key: string, id: string, fresh: boolean };
type Check = { reads: Set<string>, unfolds: Set<string>, instances: Instance[], decl: Decl };
type JS = { loop: string[], arity: number, live: number, lines: string[], tails: Set<string>, entries: Set<string> };
type Emitter = {
  ids: Map<string,string>, taken: Set<string>, entries: Set<string>,
  tails: Map<string,Set<string>>, units: Map<string,{segs:{lines:string[]}[]}>,
};
type Graph = Map<string,Set<string>>;
function link(graph: Graph, key: string, user: string) {
  let users = graph.get(key);
  if (!users) graph.set(key, users = new Set());
  users.add(user);
}
function invalidate(changes: Set<string>, graph: Graph) {
  for (const name of changes) for (const user of graph.get(name) ?? []) changes.add(user);
}

export class Generation {
  readonly checks = new Map<string,Check>();
  readonly generated = new Map<string,JS>();
  readonly edges = new Map<string,Edges>();
  readonly reduced = new Set<string>();
  readonly instances = new Map<string,Decl>();
  readonly creators = new Map<string,string>();
  readonly order: string[];
  ids = new Map<string,string>();
  reused = 0;
  emitted = 0;
  constructor(readonly library: string, book: Book) {
    this.order = [...book.order];
  }

  // Only insertions of ordinary definitions may preserve the old order.
  // Removed/reordered names, laws, templates and new constructors start over.
  private additions = new Set<string>();
  compatible(prior: Generation | undefined, book: Book) {
    if (!prior || this.library !== prior.library) return;
    let i = 0;
    for (const k of this.order) {
      if (prior.order[i] === k) { i++; continue; }
      const d = book.tlds[k];
      if (prior.checks.has(k) || prior.instances.has(k) || book.ctrs[k] ||
          d.$ !== "Def" || d.l || d.b || d.x || d.i || !d.v) return;
      this.additions.add(k);
    }
    if (i === prior.order.length) return prior;
  }

  check(book: Book, old: Generation | undefined, signature: (t: object) => string) {
    const dirty = new Set(this.additions);
    let revalidate = false;
    let globalChange = !old;
    if (old) {
      const reverse: Graph = new Map();
      const changedTypes = new Set(this.additions);
      for (const [k, check] of old.checks) {
        const d = book.tlds[k], prev = check.decl;
        if (d.T !== prev.T || d.v !== prev.v || d.i || prev.i) {
          dirty.add(k);
          if (d.$ !== "Def" || prev.$ !== "Def" || d.n !== prev.n || d.x !== prev.x ||
              d.u !== prev.u || d.l !== prev.l || !!d.i !== !!prev.i || !!d.v !== !!prev.v ||
              signature(d.T) !== signature(prev.T)) {
            changedTypes.add(k);
            globalChange = true;
          }
        }
        for (const n of check.unfolds) link(reverse, n, k);
        for (const n of check.reads) {
          const creator = old.creators.get(n);
          if (creator) link(reverse,creator,k);
        }
      }
      for (const [k, check] of old.checks) {
        if ([...check.reads].some(n => changedTypes.has(n))) dirty.add(k);
      }
      // A constructor can shadow a previously unresolved name. Never replay
      // typechecks across such a change, even for apparently unrelated defs.
      revalidate = [...changedTypes].some(k => book.tlds[k].$ === "ADT" || old?.checks.get(k)?.decl.$ === "ADT");
      // A reduced type can depend on the body of another reduced type.
      invalidate(dirty,reverse);
    }

    let current: Check | undefined;
    // Drop the tracking proxies before emission.
    let raw: Pick<Book,"tlds" | "ctrs"> | undefined;
    let replay = !!old && !revalidate;
    book.onUnfold = (k: string) => current?.unfolds.add(k);
    book.onInstance = (owner:string,key:string,id:string,fresh:boolean) =>
      current?.instances.push({owner,key,id,fresh});
    book.beforeCheck = (k: string, decl: Decl) => {
      if (!raw) {
        raw = {tlds:book.tlds, ctrs:book.ctrs};
        book.tlds = new Proxy(book.tlds, {
          get(t,key:string) { current?.reads.add(key); return t[key]; },
        });
        book.ctrs = new Proxy(book.ctrs, {
          get(t,key:string) { const c = t[key]; if (c) current?.reads.add(c.f); return c; },
        });
      }
      current = undefined;
      const cached = replay && !dirty.has(k) && old?.checks.get(k);
      if (cached && old) {
        // Replay specializations only at the same point in the same instance
        // numbering sequence. Never expose later bodies to an earlier caller.
        const pending = new Map<string,Map<string,string>>();
        for (const {owner,key,id,fresh} of cached.instances) {
          let map = pending.get(owner);
          if (!map) pending.set(owner, map = new Map(book.tmps[owner]));
          if (fresh && !map.has(key) && id === owner + "~" + (map.size + (book.instanceOffsets?.get(owner) ?? 0))) {
            map.set(key,id);
          } else if (fresh || map.get(key) !== id) {
            replay = false;
            globalChange = true;
            break;
          }
        }
        if (replay) {
          for (const [owner,map] of pending) book.tmps[owner] = map;
          for (const ins of cached.instances) if (ins.fresh) book.tlds[ins.id] = {...old.instances.get(ins.id)!};
          if (decl.$ === "Def") decl.e = cached.decl.e;
          this.checks.set(k,cached);
          this.reused++;
          return true;
        }
      }
      current = {reads:new Set(), unfolds:new Set(), instances:[], decl};
      this.checks.set(k,current);
      return false;
    };
    return (success: boolean) => {
      current = undefined;
      if (raw) Object.assign(book,raw);
      delete book.beforeCheck;
      delete book.onInstance;
      delete book.onUnfold;
      if (!success) {
        old = undefined;
        return;
      }
      for (const [k,c] of this.checks) for (const i of c.instances) if (i.fresh) {
        this.instances.set(i.id,book.tlds[i.id]);
        this.creators.set(i.id,k);
        if (dirty.has(k)) dirty.add(i.id);
      }
      if (old && revalidate) {
        globalChange = !this.isolate(old,dirty);
      } else if (old) {
        if (this.instances.size !== old.instances.size) globalChange = true;
        for (const [k, v] of this.instances) {
          const last = old.instances.get(k);
          if (!last || last.n !== v.n || (v.T !== last.T && signature(v.T) !== signature(last.T))) globalChange = true;
          if (v.e !== last?.e) dirty.add(k);
        }
      }
      this.javascript(book, globalChange ? undefined : old, dirty, revalidate);
      // Bend copies the book for generic definitions. Its elaborated terms
      // can retain callbacks even after deletion on the original book.
      // Never let one validation retain the entire chain of generations.
      old = undefined;
    };
  }

  // After a full recheck, retain JS only for a closed set of unchanged
  // definitions. Invalidate all application specializations and all callers
  // (including type-level reads) on either side of a layout change.
  private isolate(old: Generation, dirty: Set<string>) {
    const users: Graph = new Map();
    for (const [k,c] of this.checks) {
      const prev = old.checks.get(k)?.decl;
      const d = c.decl;
      if (d.$ === "ADT" || prev?.$ === "ADT") {
        if (!d.c || !prev?.c || d.c.length !== prev.c.length ||
            d.c.some((x,i) => x.k !== prev.c![i].k || x.f !== prev.c![i].f)) return false;
      }
    }
    for (const generation of [old,this]) {
      for (const id of generation.instances.keys()) dirty.add(id);
      for (const [k,c] of generation.checks) {
        for (const n of c.reads) link(users,n,k);
        for (const n of c.unfolds) link(users,n,k);
        for (const i of c.instances) link(users,i.id,k);
      }
    }
    for (const [k,edges] of old.edges) for (const [ref] of edges.refs) link(users,ref,k);
    invalidate(dirty,users);
    return true;
  }

  private javascript(book: Book, old: Generation | undefined, dirty: Set<string>, isolated: boolean) {
    // Bodies are called by name except within a tail cycle. A body edit
    // can also change the number of lambdas raised into runtime parameters,
    // or a type reduced by the emitter. Re-emit everything unless all
    // transitive callers were already isolated after a full recheck.
    // Entry wrappers only need the number of live parameters. Reopening
    // every unchanged type here would undo much of the emitter cache.
    const liveCounts = book.jsLive = new Map<string,number>();
    book.jsEdges = this.edges;
    book.onUnfold = (k: string) => this.reduced.add(k);
    book.beforeJS = (arity: (k: string) => number) => {
      if (!old) return;
      if (!isolated) for (const k of dirty) {
        const unit = old.generated.get(k);
        if (old.reduced.has(k) || (unit && unit.arity !== arity(k)) ||
            (!unit && old.edges.has(k))) {
          old = undefined;
          return;
        }
      }
      for (const k of old.reduced) if (!isolated || !dirty.has(k)) this.reduced.add(k);
      for (const [k,edges] of old.edges)
        if (!dirty.has(k) && old.generated.has(k)) this.edges.set(k,edges);
    };
    let first = true;
    book.onJS = (k:string, emit:()=>void, state:Emitter, loop:string[], arity:()=>number, live:()=>number) => {
      if (first) {
        first = false;
        // Preserve compiler-assigned names, including collisions after escaping.
        if (old) for (const [key,value] of old.ids) {
          state.ids.set(key,value);
          state.taken.add(value);
        }
      }
      const cached = !dirty.has(k) && old?.generated.get(k);
      const hit = cached && cached.loop.length === loop.length &&
        loop.every((name,i) => name === cached.loop[i] && !dirty.has(name)) && cached;
      if (hit) {
        state.units.set(k,{segs:[{lines:hit.lines}]});
        for (const e of hit.entries) state.entries.add(e);
        if (hit.tails.size) state.tails.set(k,new Set(hit.tails));
        this.generated.set(k,hit);
        liveCounts.set(k,hit.live);
      } else {
        const entries = state.entries;
        state.entries = new Set();
        let table = false;
        book.onTable = () => { table = true; };
        emit();
        this.emitted++;
        // Numeric table slots depend on whole-program traversal order.
        if (!table) this.generated.set(k,{
          loop, arity:arity(), live:live(), lines:state.units.get(k)!.segs.flatMap(seg => seg.lines),
          entries:state.entries, tails:state.tails.get(k) ?? new Set(),
        });
        for (const e of state.entries) entries.add(e);
        state.entries = entries;
      }
      this.ids = state.ids;
    };
  }
}

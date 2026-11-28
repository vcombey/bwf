"""Conservative inference over the query tree PostgreSQL has already resolved."""
from __future__ import annotations

from dataclasses import dataclass
import re
import sys


# PostgreSQL's node output escapes spaces and delimiters in values. Colons mark
# fields only at the current node depth, and Const datums include a byte array.
TOKEN = re.compile(r'[{}()[\]]|(?:\\.|[^\s{}()[\]\\])+')
CLOSING = {'{': '}', '(': ')', '[': ']'}


@dataclass
class Node:
    kind: str
    fields: dict

    def get(self, name, default=None):
        return self.fields.get(name, default)


def query_tree(serialized):
    tokens = iter(TOKEN.findall(serialized))

    def read(token):
        if token not in CLOSING:
            return None if token == '<>' else token
        items = []
        for child in tokens:
            if child == CLOSING[token]:
                break
            items.append(read(child))
        else:
            raise ValueError('Truncated PostgreSQL query tree')
        if token != '{':
            return tuple(items)
        attributes = {}
        field = None
        for value in items[1:]:
            if field is not None:
                attributes[field] = value
                field = None
            elif isinstance(value, str) and value.startswith(':'):
                field = value[1:]
            elif isinstance(value, tuple) and 'constvalue' in attributes:
                attributes['constbytes'] = value
        return Node(items[0], attributes)

    tree = read(next(tokens, ''))
    if not isinstance(tree, tuple) or len(tree) != 1 or not isinstance(tree[0], tuple) or len(tree[0]) != 1:
        raise ValueError('Expected one analyzed PostgreSQL statement')
    query = tree[0][0]
    if not kind(query, 'QUERY') or query.get('commandType') not in ('1', '2', '3', '4', '5'):
        raise ValueError('Expected a PostgreSQL query or data modification')
    return query


def kind(node, name):
    return isinstance(node, Node) and node.kind == name


def children(node, name):
    return (node.get(name) or ()) if isinstance(node, Node) else ()


def at(nodes, number):
    index = int(number or 0) - 1
    return nodes[index] if 0 <= index < len(nodes) else None


def target_list(query):
    targets = 'targetList' if query.get('commandType') == '1' else 'returningList'
    # PostgreSQL 18 stores RETURNING in a wrapper node to carry OLD/NEW aliases.
    returning = query.get('returningClause')
    if targets == 'returningList' and isinstance(returning, Node):
        return tuple(t for t in children(returning, 'exprs') if t.get('resjunk') == 'false')
    return tuple(t for t in children(query, targets) if t.get('resjunk') == 'false')


def integer_const(node):
    if not kind(node, 'CONST') or node.get('constisnull') != 'false' or node.get('constbyval') != 'true':
        return None
    widths = {'21': 2, '23': 4, '20': 8}
    width = widths.get(node.get('consttype'))
    data = node.get('constbytes')
    if not width or not data or len(data) < width:
        return None
    # The build database runs on this host. The serialized datum is a native word.
    datum = int.from_bytes(bytes(int(byte) & 255 for byte in data), sys.byteorder)
    value = datum & ((1 << (8 * width)) - 1)
    return value if value < 1 << (8 * width - 1) else None


def join_sources(node, nullable, inherited=False):
    if kind(node, 'RANGETBLREF'):
        if inherited:
            nullable.add(node.get('rtindex'))
    elif kind(node, 'JOINEXPR'):
        if inherited:
            nullable.add(node.get('rtindex'))
        join_type = node.get('jointype')
        join_sources(node.get('larg'), nullable, inherited or join_type not in ('0', '1'))
        join_sources(node.get('rarg'), nullable, inherited or join_type not in ('0', '3'))


def without_relabel(expression):
    while kind(expression, 'RELABELTYPE'):
        expression = expression.get('arg')
    return expression


class Analysis:
    def __init__(self, db, query):
        self.db = db
        self.tables = {}
        self.functions = None
        self.equals = None
        self.integer_casts = None
        self.parents = {}
        self.visit(query)

    def visit(self, query):
        nested = [relation.get('subquery') for relation in children(query, 'rtable')]
        nested += [cte.get('ctequery') for cte in children(query, 'cteList')]
        for child in nested:
            if kind(child, 'QUERY'):
                self.parents[id(child)] = query
                self.visit(child)

    def table(self, relation):
        oid = int(relation.get('relid') or 0)
        if oid not in self.tables:
            columns = self.db.execute(f"""
                select a.attnum, a.attnotnull and not exists (
                    select 1 from pg_catalog.pg_constraint n where n.conrelid = a.attrelid
                    and n.contype = 'n' and not n.convalidated and n.conkey = array[a.attnum])
                from pg_catalog.pg_attribute a join pg_catalog.pg_class c on c.oid = a.attrelid
                where c.oid = {oid} and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped
            """)
            [[inherits]] = self.db.execute(f'select exists (select from pg_catalog.pg_inherits where inhparent = {oid})')
            keys = self.db.execute(f"""
                select array_to_string(c.conkey, ',')
                from pg_catalog.pg_constraint c join pg_catalog.pg_index i on i.indexrelid = c.conindid
                where c.conrelid = {oid} and c.contype in ('p', 'u') and c.convalidated
                      and not c.condeferrable and i.indisvalid and i.indimmediate
                      and not exists (
                        select from unnest(i.indclass::oid[]) as x(oid)
                        join pg_catalog.pg_opclass o using (oid)
                        where not o.opcdefault or o.opcnamespace <> 'pg_catalog'::regnamespace)
            """)
            self.tables[oid] = (
                {attnum for attnum, required in columns if required == 't'},
                [set(key.split(',')) for [key] in keys],
                inherits == 't',
            )
        required, keys, inherits = self.tables[oid]
        return (set(), []) if inherits and relation.get('inh') != 'false' else (required, keys)

    def source_query(self, query, relation):
        if kind(relation.get('subquery'), 'QUERY'):
            return relation.get('subquery')
        if relation.get('ctelevelsup') is not None and relation.get('self_reference') == 'false':
            owner = query
            for _ in range(int(relation.get('ctelevelsup'))):
                owner = self.parents.get(id(owner))
            for cte in children(owner, 'cteList'):
                if cte.get('ctename') == relation.get('ctename') and cte.get('cterecursive') == 'false':
                    return cte.get('ctequery')
        return None

    def known_function(self, oid):
        if self.functions is None:
            self.functions = dict(self.db.execute("""
                select oid, proname from pg_catalog.pg_proc where pronamespace = 'pg_catalog'::regnamespace
                and proname in ('count', 'row_number', 'rank', 'dense_rank', 'percent_rank', 'cume_dist',
                                'json_build_object', 'jsonb_build_object', 'json_build_array', 'jsonb_build_array')
            """))
        return self.functions.get(oid)

    def bound(self, expression):
        if kind(expression, 'FUNCEXPR') and expression.get('funcresulttype') == '20':
            if self.integer_casts is None:
                self.integer_casts = {oid for [oid] in self.db.execute("""
                    select castfunc from pg_catalog.pg_cast
                    where castsource in ('smallint'::regtype, 'integer'::regtype)
                      and casttarget = 'bigint'::regtype
                """)}
            args = children(expression, 'args')
            if expression.get('funcid') in self.integer_casts and len(args) == 1:
                expression = args[0]
        return integer_const(expression)

    def nonnull(self, query, expression):
        if not isinstance(expression, Node):
            return False
        expression = without_relabel(expression)
        if kind(expression, 'CONST'):
            return expression.get('constisnull') == 'false'
        if kind(expression, 'FUNCEXPR') and self.bound(expression) is not None:
            return True
        if expression.kind in ('BOOLEANTEST', 'NULLTEST'):
            return True
        if kind(expression, 'SUBLINK'):
            return expression.get('subLinkType') == '0'  # EXISTS
        if kind(expression, 'COALESCEEXPR'):
            return any(self.nonnull(query, arg) for arg in children(expression, 'args'))
        if kind(expression, 'CASEEXPR'):
            return (self.nonnull(query, expression.get('defresult')) and
                    all(self.nonnull(query, arm.get('result')) for arm in children(expression, 'args')))
        if kind(expression, 'AGGREF'):
            return self.known_function(expression.get('aggfnoid')) == 'count'
        if kind(expression, 'WINDOWFUNC'):
            return self.known_function(expression.get('winfnoid')) in (
                'count', 'row_number', 'rank', 'dense_rank', 'percent_rank', 'cume_dist')
        if kind(expression, 'FUNCEXPR') and expression.get('funcvariadic') == 'false':
            return self.known_function(expression.get('funcid')) in (
                'json_build_object', 'jsonb_build_object', 'json_build_array', 'jsonb_build_array')
        if not kind(expression, 'VAR') or expression.get('varlevelsup') != '0':
            return False
        if expression.get('varreturningtype', '0') != '0' or query.get('groupingSets'):
            return False
        nulling = expression.get('varnullingrels')
        if nulling and nulling != ('b',):
            return False
        if 'varnullingrels' not in expression.fields:
            nullable_sources = set()
            for source in children(query.get('jointree'), 'fromlist'):
                join_sources(source, nullable_sources)
            if expression.get('varno') in nullable_sources:
                return False
        relation = at(children(query, 'rtable'), expression.get('varno'))
        if not kind(relation, 'RANGETBLENTRY'):
            return False
        attribute = expression.get('varattno')
        if relation.get('relid') and relation.get('rtekind') == '0':
            required, _ = self.table(relation)
            return attribute in required
        source = self.source_query(query, relation)
        if kind(source, 'QUERY'):
            return self.column_nonnull(source, int(attribute) - 1)
        if relation.get('joinaliasvars'):
            return self.nonnull(query, at(relation.get('joinaliasvars'), attribute))
        if relation.get('groupexprs'):
            return self.nonnull(query, at(relation.get('groupexprs'), attribute))
        if relation.get('values_lists'):
            return all(self.nonnull(query, at(values, attribute)) for values in relation.get('values_lists'))
        return False

    def column_nonnull(self, query, index):
        if index < 0:
            return False
        set_operation = query.get('setOperations')
        if set_operation:
            def branch(node):
                if kind(node, 'SETOPERATIONSTMT'):
                    return branch(node.get('larg')) and branch(node.get('rarg'))
                if not kind(node, 'RANGETBLREF'):
                    return False
                source = at(children(query, 'rtable'), node.get('rtindex'))
                return isinstance(source, Node) and kind(source.get('subquery'), 'QUERY') and self.column_nonnull(source.get('subquery'), index)
            return branch(set_operation)
        target = at(target_list(query), index + 1)
        return target is not None and self.nonnull(query, target.get('expr'))

    def unique_lookup(self, query, relation, index):
        _, keys = self.table(relation)
        if not keys:
            return False
        if self.equals is None:
            self.equals = {oid for [oid] in self.db.execute("""
                select oid from pg_catalog.pg_operator
                where oprnamespace = 'pg_catalog'::regnamespace and oprname = '=' and oprleft = oprright
            """)}

        def matched(qualifier):
            if kind(qualifier, 'BOOLEXPR') and qualifier.get('boolop') == 'and':
                return set().union(*(matched(arg) for arg in children(qualifier, 'args')))
            if not kind(qualifier, 'OPEXPR') or qualifier.get('opno') not in self.equals:
                return set()
            args = tuple(map(without_relabel, children(qualifier, 'args')))
            if len(args) != 2:
                return set()
            for var, value in (args, args[::-1]):
                if (kind(var, 'VAR') and var.get('varno') == index and var.get('varlevelsup') == '0'
                        and var.get('varcollid') == qualifier.get('inputcollid')
                        and (kind(value, 'PARAM') or kind(value, 'CONST'))):
                    return {var.get('varattno')}
            return set()

        columns = matched(query.get('jointree').get('quals'))
        return any(key <= columns for key in keys)

    def cardinality(self, query):
        # A bound of zero or one is still optional at the Bend call site.
        limit = query.get('limitCount')
        limit_count = self.bound(limit)
        if query.get('limitOption') == '0' and limit_count in (0, 1):
            return 'optional'
        offset = query.get('limitOffset')
        may_skip = bool(offset and self.bound(offset) != 0 or limit and limit_count in (None, 0))
        command = query.get('commandType')
        sources = children(query.get('jointree'), 'fromlist')
        if query.get('hasTargetSRFs') != 'false' or query.get('setOperations') or query.get('groupingSets'):
            return 'many'
        if command == '1' and query.get('hasAggs') == 'true' and not query.get('groupClause'):
            return 'optional' if query.get('havingQual') or may_skip else 'one'
        if not sources:
            if command == '3':
                return 'optional'
            if command == '1':
                return 'optional' if query.get('jointree').get('quals') or may_skip else 'one'
        if len(sources) != 1 or not kind(sources[0], 'RANGETBLREF'):
            return 'many'
        index = sources[0].get('rtindex')
        relation = at(children(query, 'rtable'), index)
        if not kind(relation, 'RANGETBLENTRY'):
            return 'many'
        if command in ('1', '2', '4') and relation.get('rtekind') == '0' and self.unique_lookup(query, relation, index):
            return 'optional'
        source = self.source_query(query, relation)
        if kind(source, 'QUERY'):
            bound = self.cardinality(source)
        elif len(children(relation, 'values_lists')) == 1:
            bound = 'one'
        else:
            return 'many'
        if command != '1' or query.get('jointree').get('quals') or query.get('havingQual') or may_skip:
            return 'many' if bound == 'many' else 'optional'
        return bound


def infer(db, serialized, size):
    query = query_tree(serialized)
    analysis = Analysis(db, query)
    if len(target_list(query)) != size:
        return analysis.cardinality(query), [True] * size
    return analysis.cardinality(query), [not analysis.column_nonnull(query, index) for index in range(size)]

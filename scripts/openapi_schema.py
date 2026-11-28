"""Naming and schema normalization shared by the URL and JSON generators."""

import re

ANNOTATIONS = {
    'description',
    'title',
    'example',
    'examples',
    'default',
    'deprecated',
    'externalDocs',
    '$comment',
}
RESERVED = {'_', 'type', 'def', 'match', 'case', 'do', 'return', 'import', 'as', 'if', 'else'}


# These unqualified names appear in generated Bend or its automatically imported Base module.
BASE_NAMES = set(
    """
Data Type Kind Empty Unit Bool Cmp Either Sigma Nat Maybe Result List U32 F32 Char String
Array Image Event Map IO App Pair File Some None Done Fail True False LT EQ GT Inl Inr Tuple Zero
Succ Nil Con WNil WCon Chr SNil SCon MTip MLeaf MNode Emit Halt
""".split()
)


def identifier(name):
    if not isinstance(name, str) or not name:
        raise ValueError(f'Expected a nonempty name, got {name!r}')
    # Escape the prefix itself to keep the mapping injective.
    if re.fullmatch(r'[A-Za-z_][A-Za-z_0-9]*', name) and not name.startswith('bwf_') and name not in RESERVED:
        return name
    return 'bwf_' + ''.join(c if c.isascii() and c.isalnum() else f'_{ord(c):x}_' for c in name)


def type_name(name):
    name = identifier(name)
    label = name[0].upper() + name[1:]
    if label in BASE_NAMES or label.startswith("BwfBase_"):
        return "BwfBase_" + name.encode().hex()
    return label


def nullable_branch(schema):
    types = schema.get('type')
    if isinstance(types, list):
        if len(types) == 2 and 'null' in types and len(set(types)) == 2:
            inner = dict(schema, type=next(t for t in types if t != 'null'))
            # In JSON Schema the enum is an independent constraint.
            if 'enum' in inner:
                if None not in inner['enum']:
                    return False, inner
                inner['enum'] = [v for v in inner['enum'] if v is not None]
                if not inner['enum']:
                    # An independent constraint such as "not" may also reject null.
                    # Preserve it for the generator's ordinary support checks.
                    return False, {
                        **{k: v for k, v in schema.items() if k not in ('type', 'enum')},
                        'type': 'null',
                    }
            return True, inner
        return False, schema
    for keyword in ('anyOf', 'oneOf'):
        if set(schema) == {keyword} and isinstance(schema[keyword], list) and len(schema[keyword]) == 2:
            a, b = schema[keyword]
            if a == {'type': 'null'} or b == {'type': 'null'}:
                inner = b if a == {'type': 'null'} else a
                # oneOf needs disjoint sets; only collapse a known non-null branch.
                if keyword == 'anyOf' or (
                    isinstance(inner, dict) and isinstance(inner.get('type'), str) and inner['type'] != 'null'
                ):
                    return True, inner
    return False, schema

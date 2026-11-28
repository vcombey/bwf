import Base
import ../../../libs/http/Text.bend as Text
import ../../../libs/sql/Sql.bend as Sql

type Entry is Data:
  Entry{slug: String, title: String, description: String, body: String, username: String, published: String, tags: String, likes: Sql.Integer, favorited: Bool, owner: Bool, following: Bool}

type Profile is Data:
  Profile{username: String, bio: String, image: String, following: Bool, owner: Bool}

type Comment is Data:
  Comment{id: Sql.Integer, username: String, body: String, published: String, owner: Bool}

type Settings is Data:
  Settings{username: String, email: String, bio: String, image: String}

type Filter is Data:
  Filter{tag: String, author: String, favorited: String, subscribed: Bool, offset: Sql.Integer}

def entries(database: String, +viewer: String, filter: Filter) -> IO(Sql.Outcome(List<&2, Entry>)):
  Filter{+tag, +author, +favorited, subscribed, offset} = filter
  do IO<Sql.Outcome(List<&2, Entry>)>:
    rows <- sql(database) as Entry """
      SELECT a.slug, a.title, a.description, ''::text AS body, u.username,
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(array_to_string(a.tags, ','), '') AS tags,
        COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS likes,
        EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS favorited,
        COALESCE(a.author_id = ${viewer}, false) AS owner,
        EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}) AS following
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE (${tag}::text = '' OR a.tags @> ARRAY[${tag}::text])
        AND (${author}::text = '' OR u.username = ${author})
        AND (${favorited}::text = '' OR EXISTS (
          SELECT FROM article_favorites f JOIN users fan ON fan.id = f.user_id
          WHERE f.article_id = a.id AND fan.username = ${favorited}))
        AND (NOT ${subscribed}::boolean OR EXISTS (
          SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}))
      ORDER BY a.created_at DESC, a.id DESC LIMIT 11 OFFSET ${offset}::bigint
    """
    return rows

def article(database: String, +viewer: String, +slug: String) -> IO(Sql.Outcome(Maybe<&2, Entry>)):
  do IO<Sql.Outcome(Maybe<&2, Entry>)>:
    row <- sql(database) as Entry """
      SELECT a.slug, a.title, a.description, a.body, u.username,
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(array_to_string(a.tags, ','), '') AS tags,
        COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS likes,
        EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS favorited,
        COALESCE(a.author_id = ${viewer}, false) AS owner,
        EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}) AS following
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE a.slug = ${slug} OR a.id = ${slug}
      ORDER BY (a.slug = ${slug}) DESC LIMIT 1
    """
    return row

def tags(database: String) -> IO(Sql.Outcome(List<&2, String>)):
  do IO<Sql.Outcome(List<&2, String>)>:
    rows <- sql(database) """
      SELECT COALESCE(tag, '') FROM articles CROSS JOIN LATERAL unnest(tags) AS tag
      WHERE tag <> '' GROUP BY tag ORDER BY count(*) DESC, tag LIMIT 40
    """
    return rows

def profile(database: String, +viewer: String, username: String) -> IO(Sql.Outcome(Maybe<&2, Profile>)):
  do IO<Sql.Outcome(Maybe<&2, Profile>)>:
    row <- sql(database) as Profile """
      SELECT u.username, COALESCE(u.bio, '') AS bio, COALESCE(u.image, '') AS image,
        EXISTS (SELECT FROM follows f WHERE f.followed = u.id AND f.follower = ${viewer}) AS following,
        COALESCE(u.id = ${viewer}, false) AS owner
      FROM users u WHERE u.username = ${username} LIMIT 1
    """
    return row

def comments(database: String, viewer: String, slug: String) -> IO(Sql.Outcome(List<&2, Comment>)):
  do IO<Sql.Outcome(List<&2, Comment>)>:
    rows <- sql(database) as Comment """
      SELECT c.id, u.username, c.body, COALESCE(to_char(c.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(c.author_id = ${viewer}, false) AS owner
      FROM article_comments c JOIN users u ON u.id = c.author_id JOIN articles a ON a.id = c.article_id
      WHERE a.slug = ${slug} ORDER BY c.id DESC
    """
    return rows

def settings(database: String, user: String) -> IO(Sql.Outcome(Maybe<&2, Settings>)):
  do IO<Sql.Outcome(Maybe<&2, Settings>)>:
    row <- sql(database) as Settings """
      SELECT username, email, COALESCE(bio, '') AS bio, COALESCE(image, '') AS image
      FROM users WHERE id = ${user}
    """
    return row

def value(fields: List<&2, Text.Field>, key: String) -> String:
  Text.value_or(Text.lookup(fields, key), "")

def page_number(digits: String, fuel: Nat, acc: Nat) -> Nat:
  match digits fuel:
    case SNil{} _: acc
    case SCon{+c, rest} 1n+n:
      Text.choose(Nat, Char.is_digit(c), page_number(rest, n, Nat.add(Nat.mul(acc, 10n), U32.to_nat(U32.mod(U32.sub(Char.to_u32(c), 48), 10)))), 0n)
    case _ _: 0n

def offset_of(page: Nat) -> Sql.Integer:
  Sql.Integer{Nat.show(Nat.mul(page, 10n))}

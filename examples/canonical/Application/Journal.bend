import Base
import ../../../libs/http/Text.bend as Text
import ../../../libs/sql/Sql.bend as Sql

type Article is Data:
  Article{slug: String, title: String, description: String, body: String, username: String, published: String, tags: String, favorites_count: Sql.Integer, favorited: Bool, owner: Bool, following: Bool}

type Profile is Data:
  Profile{username: String, bio: String, image: String, following: Bool, owner: Bool}

type Comment is Data:
  Comment{id: Sql.Integer, username: String, body: String, published: String, owner: Bool}

type Settings is Data:
  Settings{username: String, email: String, bio: String, image: String}

type Filter is Data:
  Filter{tag: String, author: String, favorited: String, subscribed: Bool, offset: Sql.Integer}

def list_articles(database: String, +viewer: String, filter: Filter) -> IO(Sql.Outcome(List<&2, Article>)):
  Filter{+tag, +author, +favorited, subscribed, offset} = filter
  do IO<Sql.Outcome(List<&2, Article>)>:
    rows <- sql(database) as Article """
      SELECT a.slug, a.title, a.description, ''::text AS body, u.username,
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(array_to_string(a.tags, ','), '') AS tags,
        COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS favorites_count,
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

def article(database: String, +viewer: String, +slug: String) -> IO(Sql.Outcome(Maybe<&2, Article>)):
  do IO<Sql.Outcome(Maybe<&2, Article>)>:
    row <- sql(database) as Article """
      SELECT a.slug, a.title, a.description, a.body, u.username,
        COALESCE(to_char(a.created_at, 'Mon DD, YYYY'), '') AS published,
        COALESCE(array_to_string(a.tags, ','), '') AS tags,
        COALESCE((SELECT count(*) FROM article_favorites f WHERE f.article_id = a.id), 0) AS favorites_count,
        EXISTS (SELECT FROM article_favorites f WHERE f.article_id = a.id AND f.user_id = ${viewer}) AS favorited,
        COALESCE(a.author_id = ${viewer}, false) AS owner,
        EXISTS (SELECT FROM follows f WHERE f.followed = a.author_id AND f.follower = ${viewer}) AS following
      FROM articles a JOIN users u ON u.id = a.author_id
      WHERE a.slug = ${slug} OR a.id = ${slug}
      ORDER BY (a.slug = ${slug}) DESC LIMIT 1
    """
    return row

def offset_of(page: U32) -> Sql.Integer:
  Sql.Integer{U32.show(U32.mul(page, 10))}

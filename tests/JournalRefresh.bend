import Base
import ./Probe.bend as Probe
import ../examples/canonical/Gen/Types.bend as Gen
import ../examples/canonical/routes/get.bend as Home
import ../examples/canonical/routes/profile/_username/get.bend as Profile
import bend-web-framework@0.1.2.0/RefreshPolicy.bend as Refresh
import bend-web-framework@0.1.2.0/Sql.bend as Sql

def article(author: Gen.UserId, tag: String) -> Gen.Article:
  Gen.Article{Sql.Id{"00000000-0000-0000-0000-000000000000", Unit{}}, author, Gen.ArticleTitle{"Title", Unit{}}, Gen.ArticleBody{"Body", Unit{}},
    Gen.ArticleCreatedAt{Sql.Timestamp{"2026-01-01 00:00:00+00"}},
    Gen.ArticleSlug{"post", Unit{}}, Gen.ArticleDescription{"", Unit{}}, [Some{Gen.ArticleTags{tag}}], Gen.ArticleUpdatedAt{Sql.Timestamp{"2026-01-02 00:00:00+00"}}}

def watches_follows(filter: Refresh.Filter) -> Bool:
  Refresh.Filter{tables, _} = filter
  List.contains(~String, ~String.eq, tables, "follows")

def run() -> IO(Unit):
  +alice = {Sql.Id{"00000000-0000-0000-0000-000000000001", Unit{}} : Gen.UserId}
  +bob = {Sql.Id{"00000000-0000-0000-0000-000000000002", Unit{}} : Gen.UserId}
  +reader = {Sql.Id{"00000000-0000-0000-0000-000000000003", Unit{}} : Gen.UserId}
  +a = article(alice, "maps")
  +b = article(bob, "music")
  +following = {Gen.Follow{reader, alice} : Gen.Follow}
  +other = {Gen.Follow{reader, bob} : Gen.Follow}
  do IO<Unit>:
    Probe.expect(Bool.not(watches_follows(Home.home_filter(Some{reader}, False{}, Gen.HomeQuery{None{}, None{}, None{}}))), "Global feed watches follows")
    Probe.expect(watches_follows(Home.home_filter(Some{reader}, False{}, Gen.HomeQuery{None{}, Some{Gen.Following{}}, None{}})), "Following feed ignores follows")
    Probe.expect(Bool.not(Home.should_refresh("", False{}, Some{bob}, [Refresh.Insert{following}], [], [], [])), "Another reader changed a follow")
    Probe.expect(Home.should_refresh("", False{}, Some{reader}, [Refresh.Delete{following}], [], [], []), "Unfollow missed")
    Probe.expect(Bool.not(Home.should_refresh("maps", True{}, None{}, [], [Refresh.Insert{b}], [], [])), "Unrelated tag affected fragment")
    Probe.expect(Home.should_refresh("maps", False{}, None{}, [], [Refresh.Insert{b}], [], []), "Popular tags missed")
    Probe.expect(Bool.not(Home.should_refresh("maps", False{}, None{}, [], [Refresh.Update{b, b}], [], [])), "Unchanged tags affected unrelated feed")
    Probe.expect(Home.should_refresh("maps", True{}, None{}, [], [Refresh.Update{a, b}], [], []), "Article left tag")
    Probe.expect(Home.should_refresh("maps", True{}, None{}, [], [Refresh.Update{b, a}], [], []), "Article entered tag")
    Probe.expect(Bool.not(Profile.should_refresh(alice, False{}, Some{reader}, [Refresh.Insert{other}], [Refresh.Insert{b}], [], [])), "Bob refreshed Alice's publications")
    Probe.expect(Profile.should_refresh(alice, False{}, Some{reader}, [Refresh.Update{following, other}], [], [], []), "Profile lost a follower")
    Probe.expect(Profile.should_refresh(alice, False{}, None{}, [], [Refresh.Update{a, b}], [], []), "Article left profile")
    Probe.expect(Profile.should_refresh(alice, False{}, None{}, [], [Refresh.Update{b, a}], [], []), "Article entered profile")
    Probe.expect(Bool.not(Profile.should_refresh(alice, True{}, None{}, [], [Refresh.Insert{b}], [], [])), "New article already in favorites")
    Probe.expect(Profile.should_refresh(alice, True{}, None{}, [], [Refresh.Update{b, b}], [], []), "Favorite by another author changed")
    Probe.expect(Profile.should_refresh(alice, False{}, None{}, [], [Refresh.Insert{b}], [Refresh.Insert{Gen.ArticleFavorite{reader, Sql.Id{"00000000-0000-0000-0000-000000000000", Unit{}}}}], []), "Favorite count lost in a mixed batch")

import uuid

import pytest
from rest_framework.test import APIClient

from plandit.core.models import Profile
from plandit.friends.models import FriendInvite, FriendRequest, Username, username_problem

from .conftest import make_token

pytestmark = pytest.mark.django_db


def client_for(name: str, email: str | None = None) -> tuple[APIClient, uuid.UUID]:
    user_id = uuid.uuid4()
    client = APIClient()
    token = make_token(user_id, email=email or f"{name.lower()}@example.edu", name=name)
    client.credentials(HTTP_AUTHORIZATION=f"Bearer {token}")
    return client, user_id


@pytest.fixture
def sofia():
    client, user_id = client_for("Sofia Martinez")
    assert client.put("/api/friends/username/", {"username": "sofia.m"}, format="json").status_code == 200
    return client, user_id


@pytest.fixture
def amara():
    client, user_id = client_for("Amara Okafor")
    assert client.put("/api/friends/username/", {"username": "amara_o"}, format="json").status_code == 200
    return client, user_id


# --- Usernames ---


@pytest.mark.parametrize(
    ("raw", "ok"),
    [
        ("sofia", True),
        ("sofia.m_2", True),
        ("ab", False),
        ("x" * 21, False),
        ("_sofia", False),
        ("sofia.", False),
        ("so..fia", False),
        ("so fia", False),
        ("Sofía", False),
        ("admin", False),
        ("plandit", False),
    ],
)
def test_username_rules(raw, ok):
    from plandit.friends.models import clean_username

    assert (username_problem(clean_username(raw)) is None) == ok


def test_choosing_a_username_lowercases_and_drops_the_at(sofia):
    client, user_id = sofia
    response = client.put("/api/friends/username/", {"username": "  @Sofia.Martinez "}, format="json")
    assert response.status_code == 200
    assert response.json() == {"username": "sofia.martinez"}
    assert Username.objects.get(profile_id=user_id).handle == "sofia.martinez"
    assert client.get("/api/friends/").json()["username"] == "sofia.martinez"


def test_a_taken_username_is_refused(sofia):
    other, _ = client_for("Other")
    response = other.put("/api/friends/username/", {"username": "Sofia.M"}, format="json")
    assert response.status_code == 409
    assert response.json()["detail"] == "That username is taken."


def test_a_bad_username_says_why(sofia):
    client, _ = sofia
    response = client.put("/api/friends/username/", {"username": "a"}, format="json")
    assert response.status_code == 400
    assert "3 to 20" in response.json()["detail"]


def test_friends_needs_an_account(api_client):
    for method, path in [
        ("get", "/api/friends/"),
        ("put", "/api/friends/username/"),
        ("get", "/api/friends/search/?q=so"),
        ("post", "/api/friends/requests/"),
        ("get", "/api/friends/invite/"),
    ]:
        assert getattr(api_client, method)(path).status_code in (401, 403), path


# --- Search ---


def test_search_finds_usernames_by_prefix_with_first_names_only(sofia, amara):
    client, _ = amara
    results = client.get("/api/friends/search/?q=@SOF").json()["results"]
    assert results == [{"username": "sofia.m", "firstName": "Sofia", "status": "none"}]
    assert "Martinez" not in str(results), "only the first name"


def test_search_needs_two_characters_and_skips_yourself(sofia):
    client, _ = sofia
    assert client.get("/api/friends/search/?q=s").json()["results"] == []
    assert client.get("/api/friends/search/?q=sofia").json()["results"] == []


def test_people_without_a_username_cant_be_found(sofia):
    client_for("No Handle")  # never chose a username
    client, _ = sofia
    assert client.get("/api/friends/search/?q=no").json()["results"] == []


# --- Requests ---


def test_a_request_shows_on_both_sides_and_accepting_makes_friends(sofia, amara):
    sofia_client, _ = sofia
    amara_client, _ = amara
    response = sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    assert response.status_code == 201
    assert response.json() == {"status": "requested"}

    sofia_view = sofia_client.get("/api/friends/").json()
    assert [p["username"] for p in sofia_view["outgoing"]] == ["amara_o"]
    amara_view = amara_client.get("/api/friends/").json()
    assert [p["username"] for p in amara_view["incoming"]] == ["sofia.m"]
    assert amara_client.get("/api/friends/search/?q=sof").json()["results"][0]["status"] == "incoming"
    assert sofia_client.get("/api/friends/search/?q=ama").json()["results"][0]["status"] == "requested"

    request_id = amara_view["incoming"][0]["id"]
    assert amara_client.post(f"/api/friends/requests/{request_id}/accept/").json() == {"status": "friends"}
    assert sofia_client.get("/api/friends/").json()["friends"] == [{"username": "amara_o", "firstName": "Amara"}]
    assert amara_client.get("/api/friends/").json()["friends"] == [{"username": "sofia.m", "firstName": "Sofia"}]


def test_asking_someone_who_already_asked_you_makes_you_friends(sofia, amara):
    sofia_client, _ = sofia
    amara_client, _ = amara
    sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    response = amara_client.post("/api/friends/requests/", {"username": "sofia.m"}, format="json")
    assert response.json() == {"status": "friends"}
    assert FriendRequest.objects.count() == 1


def test_asking_twice_or_asking_a_friend_changes_nothing(sofia, amara):
    sofia_client, _ = sofia
    sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    again = sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    assert again.status_code == 200
    assert again.json() == {"status": "requested"}
    assert FriendRequest.objects.count() == 1


def test_you_cant_ask_yourself_or_a_stranger(sofia):
    client, _ = sofia
    assert client.post("/api/friends/requests/", {"username": "sofia.m"}, format="json").status_code == 400
    assert client.post("/api/friends/requests/", {"username": "nobody"}, format="json").status_code == 404


def test_only_the_person_asked_can_accept(sofia, amara):
    sofia_client, _ = sofia
    sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    request_id = FriendRequest.objects.get().pk
    assert sofia_client.post(f"/api/friends/requests/{request_id}/accept/").status_code == 404
    stranger, _ = client_for("Stranger")
    assert stranger.post(f"/api/friends/requests/{request_id}/accept/").status_code == 404


def test_declining_or_cancelling_removes_the_request(sofia, amara):
    sofia_client, _ = sofia
    amara_client, _ = amara
    sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    request_id = FriendRequest.objects.get().pk
    stranger, _ = client_for("Stranger")
    assert stranger.delete(f"/api/friends/requests/{request_id}/").status_code == 404
    assert amara_client.delete(f"/api/friends/requests/{request_id}/").status_code == 204
    assert FriendRequest.objects.count() == 0

    sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    request_id = FriendRequest.objects.get().pk
    assert sofia_client.delete(f"/api/friends/requests/{request_id}/").status_code == 204, "cancel"
    assert FriendRequest.objects.count() == 0


def test_either_friend_can_unfriend(sofia, amara):
    sofia_client, _ = sofia
    amara_client, _ = amara
    amara_client.post("/api/friends/requests/", {"username": "sofia.m"}, format="json")
    sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")  # accepts
    assert sofia_client.delete("/api/friends/amara_o/").status_code == 204
    assert amara_client.get("/api/friends/").json()["friends"] == []
    assert sofia_client.delete("/api/friends/amara_o/").status_code == 404


def test_a_pending_request_cant_be_removed_as_a_friend(sofia, amara):
    sofia_client, _ = sofia
    sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    assert sofia_client.delete("/api/friends/amara_o/").status_code == 404
    assert FriendRequest.objects.count() == 1


# --- Invite links ---


def test_an_invite_link_makes_friends_in_one_tap(sofia):
    sofia_client, sofia_id = sofia
    url = sofia_client.get("/api/friends/invite/").json()["url"]
    token = FriendInvite.objects.get(profile_id=sofia_id).token
    assert url == f"http://testserver/f/{token}"
    assert sofia_client.get("/api/friends/invite/").json()["url"] == url, "the same link until replaced"

    newcomer, _ = client_for("Grace Lee")  # no username needed to accept
    response = newcomer.post(f"/api/friends/invite/{token}/accept/")
    assert response.json() == {"status": "friends", "username": "sofia.m", "firstName": "Sofia"}
    assert newcomer.get("/api/friends/").json()["friends"] == [{"username": "sofia.m", "firstName": "Sofia"}]
    assert sofia_client.get("/api/friends/").json()["friends"] == [{"username": None, "firstName": "Grace"}]


def test_an_invite_accepts_a_pending_request(sofia, amara):
    sofia_client, sofia_id = sofia
    amara_client, _ = amara
    amara_client.post("/api/friends/requests/", {"username": "sofia.m"}, format="json")
    sofia_client.get("/api/friends/invite/")
    token = FriendInvite.objects.get(profile_id=sofia_id).token
    assert amara_client.post(f"/api/friends/invite/{token}/accept/").json()["status"] == "friends"
    assert FriendRequest.objects.count() == 1
    assert FriendRequest.objects.get().status == "accepted"


def test_a_new_link_stops_the_old_one(sofia):
    sofia_client, sofia_id = sofia
    sofia_client.get("/api/friends/invite/")
    old = FriendInvite.objects.get(profile_id=sofia_id).token
    new_url = sofia_client.post("/api/friends/invite/").json()["url"]
    assert old not in new_url
    other, _ = client_for("Other")
    assert other.post(f"/api/friends/invite/{old}/accept/").status_code == 404


def test_your_own_invite_does_nothing(sofia):
    sofia_client, sofia_id = sofia
    sofia_client.get("/api/friends/invite/")
    token = FriendInvite.objects.get(profile_id=sofia_id).token
    assert sofia_client.post(f"/api/friends/invite/{token}/accept/").status_code == 400


def test_the_invite_page_shows_a_first_name_and_escapes_it(api_client):
    client, user_id = client_for("<b>Andre</b> Thompson")
    client.put("/api/friends/username/", {"username": "andre.t"}, format="json")
    client.get("/api/friends/invite/")
    token = FriendInvite.objects.get(profile_id=user_id).token
    response = api_client.get(f"/f/{token}")
    assert response.status_code == 200
    html = response.content.decode()
    assert "@andre.t" in html
    assert "<b>Andre</b>" not in html
    assert "Thompson" not in html
    assert response["X-Robots-Tag"] == "noindex, nofollow"
    assert api_client.get("/f/doesnotexist").status_code == 404


# --- Account deletion ---


def test_deleting_an_account_removes_its_username_requests_friendships_and_invite(sofia, amara):
    sofia_client, sofia_id = sofia
    amara_client, _ = amara
    sofia_client.post("/api/friends/requests/", {"username": "amara_o"}, format="json")
    amara_client.post("/api/friends/requests/", {"username": "sofia.m"}, format="json")
    sofia_client.get("/api/friends/invite/")
    Profile.objects.filter(pk=sofia_id).delete()
    assert not Username.objects.filter(profile_id=sofia_id).exists()
    assert FriendRequest.objects.count() == 0
    assert FriendInvite.objects.count() == 0
    assert amara_client.get("/api/friends/").json()["friends"] == []
    assert amara_client.get("/api/friends/search/?q=sof").json()["results"] == []

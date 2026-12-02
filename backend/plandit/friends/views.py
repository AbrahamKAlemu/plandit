from django.conf import settings
from django.db import IntegrityError, transaction
from django.db.models import Q
from django.shortcuts import render
from django.utils import timezone
from rest_framework import status
from rest_framework.response import Response
from rest_framework.throttling import UserRateThrottle
from rest_framework.views import APIView

from plandit.core.models import Profile

from .models import (
    FriendInvite,
    FriendRequest,
    FriendRequestStatus,
    Username,
    clean_username,
    new_invite_token,
    username_problem,
)

SEARCH_LIMIT = 10
SEARCH_MIN = 2


class FriendSearchThrottle(UserRateThrottle):
    scope = "friend_search"


class FriendRequestThrottle(UserRateThrottle):
    scope = "friend_requests"


def first_name(profile: Profile) -> str:
    """Only the first word of the name: friends see enough to recognize you, not your full name."""
    parts = (profile.name or "").split()
    return parts[0][:40] if parts else ""


def person(profile: Profile) -> dict:
    handle = getattr(getattr(profile, "username", None), "handle", None)
    return {"username": handle, "firstName": first_name(profile)}


def handle_of(profile: Profile) -> str | None:
    return Username.objects.filter(profile=profile).values_list("handle", flat=True).first()


def invite_url(request, token: str) -> str:
    base = getattr(settings, "SHARE_BASE_URL", "") or request.build_absolute_uri("/").rstrip("/")
    return f"{base.rstrip('/')}/f/{token}"


def relation(me: Profile, other: Profile) -> str:
    """none, requested (I asked), incoming (they asked) or friends."""
    found = FriendRequest.between(me, other).first()
    if found is None:
        return "none"
    if found.status == FriendRequestStatus.ACCEPTED:
        return "friends"
    return "requested" if found.from_profile_id == me.pk else "incoming"


def become_friends(me: Profile, other: Profile) -> FriendRequest:
    """Friends now, whatever was there: an existing request is accepted, otherwise one is made accepted."""
    with transaction.atomic():
        existing = FriendRequest.between(me, other).select_for_update().first()
        if existing is None:
            return FriendRequest.objects.create(
                from_profile=other, to_profile=me, status=FriendRequestStatus.ACCEPTED, accepted_at=timezone.now()
            )
        if existing.status != FriendRequestStatus.ACCEPTED:
            existing.status = FriendRequestStatus.ACCEPTED
            existing.accepted_at = timezone.now()
            existing.save(update_fields=["status", "accepted_at"])
        return existing


class FriendsView(APIView):
    """GET /api/friends/: my username, friends, and requests in and out."""

    def get(self, request):
        me = request.user
        rows = (
            FriendRequest.objects.filter(Q(from_profile=me) | Q(to_profile=me))
            .select_related("from_profile__username", "to_profile__username")
            .order_by("-accepted_at", "-created_at")
        )
        friends, incoming, outgoing = [], [], []
        for row in rows:
            other = row.to_profile if row.from_profile_id == me.pk else row.from_profile
            if row.status == FriendRequestStatus.ACCEPTED:
                friends.append(person(other))
            elif row.to_profile_id == me.pk:
                incoming.append({"id": row.pk, **person(other)})
            else:
                outgoing.append({"id": row.pk, **person(other)})
        friends.sort(key=lambda p: (p["firstName"].lower(), p["username"] or ""))
        return Response({"username": handle_of(me), "friends": friends, "incoming": incoming, "outgoing": outgoing})


class UsernameView(APIView):
    """PUT /api/friends/username/ {"username": "..."}: choose or change my username."""

    def put(self, request):
        handle = clean_username(str(request.data.get("username", "")))
        problem = username_problem(handle)
        if problem:
            return Response({"detail": problem}, status=status.HTTP_400_BAD_REQUEST)
        if Username.objects.filter(handle=handle).exclude(profile=request.user).exists():
            return Response({"detail": "That username is taken."}, status=status.HTTP_409_CONFLICT)
        try:
            with transaction.atomic():
                Username.objects.update_or_create(profile=request.user, defaults={"handle": handle})
        except IntegrityError:
            # Taken by someone else in the same moment, or the account is being deleted.
            return Response({"detail": "That username is taken."}, status=status.HTTP_409_CONFLICT)
        return Response({"username": handle})


class SearchView(APIView):
    """GET /api/friends/search/?q=: people whose username starts with q. Only people who chose a
    username can be found. Shows their first name and how they relate to me."""

    throttle_classes = [FriendSearchThrottle]

    def get(self, request):
        query = clean_username(request.query_params.get("q", ""))
        if len(query) < SEARCH_MIN:
            return Response({"results": []})
        me = request.user
        matches = (
            Username.objects.filter(handle__startswith=query)
            .exclude(profile=me)
            .select_related("profile")
            .order_by("handle")[:SEARCH_LIMIT]
        )
        results = [
            {"username": m.handle, "firstName": first_name(m.profile), "status": relation(me, m.profile)}
            for m in matches
        ]
        return Response({"results": results})


class RequestsView(APIView):
    """POST /api/friends/requests/ {"username": "..."}: ask to be friends. If they already asked
    me, that's a yes and we're friends."""

    throttle_classes = [FriendRequestThrottle]

    def post(self, request):
        me = request.user
        handle = clean_username(str(request.data.get("username", "")))
        target = Username.objects.filter(handle=handle).select_related("profile").first()
        if target is None:
            return Response({"detail": "No one has that username."}, status=status.HTTP_404_NOT_FOUND)
        other = target.profile
        if other.pk == me.pk:
            return Response({"detail": "That's you."}, status=status.HTTP_400_BAD_REQUEST)
        current = relation(me, other)
        if current == "incoming":
            become_friends(me, other)
            return Response({"status": "friends"})
        if current in ("friends", "requested"):
            return Response({"status": current})
        try:
            with transaction.atomic():
                FriendRequest.objects.create(from_profile=me, to_profile=other)
        except IntegrityError:
            # They asked at the same moment, or one of the accounts is being deleted.
            return Response({"status": relation(me, other)})
        return Response({"status": "requested"}, status=status.HTTP_201_CREATED)


class RequestDetailView(APIView):
    """DELETE /api/friends/requests/<id>/: cancel mine or decline theirs (pending only)."""

    def delete(self, request, request_id):
        me = request.user
        deleted, _ = (
            FriendRequest.objects.filter(pk=request_id, status=FriendRequestStatus.PENDING)
            .filter(Q(from_profile=me) | Q(to_profile=me))
            .delete()
        )
        return Response(status=status.HTTP_204_NO_CONTENT if deleted else status.HTTP_404_NOT_FOUND)


class AcceptRequestView(APIView):
    """POST /api/friends/requests/<id>/accept/: say yes to a request sent to me."""

    def post(self, request, request_id):
        me = request.user
        with transaction.atomic():
            row = (
                FriendRequest.objects.select_for_update()
                .filter(pk=request_id, to_profile=me, status=FriendRequestStatus.PENDING)
                .first()
            )
            if row is None:
                return Response(status=status.HTTP_404_NOT_FOUND)
            row.status = FriendRequestStatus.ACCEPTED
            row.accepted_at = timezone.now()
            row.save(update_fields=["status", "accepted_at"])
        return Response({"status": "friends"})


class FriendDetailView(APIView):
    """DELETE /api/friends/<username>/: unfriend. Either of us can."""

    def delete(self, request, username):
        me = request.user
        other = Username.objects.filter(handle=clean_username(username)).values_list("profile_id", flat=True).first()
        if other is None:
            return Response(status=status.HTTP_404_NOT_FOUND)
        deleted, _ = FriendRequest.objects.filter(
            Q(from_profile=me, to_profile_id=other) | Q(from_profile_id=other, to_profile=me),
            status=FriendRequestStatus.ACCEPTED,
        ).delete()
        return Response(status=status.HTTP_204_NO_CONTENT if deleted else status.HTTP_404_NOT_FOUND)


class InviteView(APIView):
    """GET /api/friends/invite/: my invite link. POST: a new one; the old link stops working."""

    def get(self, request):
        invite, _ = FriendInvite.objects.get_or_create(profile=request.user)
        return Response({"url": invite_url(request, invite.token)})

    def post(self, request):
        invite, _ = FriendInvite.objects.update_or_create(profile=request.user, defaults={"token": new_invite_token()})
        return Response({"url": invite_url(request, invite.token)})


class AcceptInviteView(APIView):
    """POST /api/friends/invite/<token>/accept/: open someone's invite link in the app. We're friends."""

    throttle_classes = [FriendRequestThrottle]

    def post(self, request, token):
        invite = FriendInvite.objects.filter(token=token).select_related("profile").first()
        if invite is None:
            return Response({"detail": "This invite link doesn't work anymore."}, status=status.HTTP_404_NOT_FOUND)
        me = request.user
        if invite.profile_id == me.pk:
            return Response({"detail": "That's your own invite link."}, status=status.HTTP_400_BAD_REQUEST)
        try:
            become_friends(me, invite.profile)
        except IntegrityError:
            return Response({"detail": "This invite link doesn't work anymore."}, status=status.HTTP_404_NOT_FOUND)
        return Response({"status": "friends", **person(invite.profile)})


def invite_page(request, token):
    """GET /f/<token>: what a friend sees when they open the link outside the app."""
    invite = FriendInvite.objects.filter(token=token).select_related("profile").first()
    if invite is None:
        response = render(request, "friends/invite_not_found.html", status=404)
    else:
        response = render(
            request,
            "friends/invite.html",
            {
                "name": first_name(invite.profile),
                "username": handle_of(invite.profile),
                "url": invite_url(request, token),
            },
        )
    response["X-Robots-Tag"] = "noindex, nofollow"
    response["Referrer-Policy"] = "no-referrer"
    response["Cache-Control"] = "no-store"
    return response

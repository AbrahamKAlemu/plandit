import re
import secrets

from django.db import models
from django.db.models import Q

from plandit.core.models import Profile

USERNAME_MIN = 3
USERNAME_MAX = 20
# Lowercase letters, digits, dots and underscores; starts and ends with a letter or digit.
USERNAME_PATTERN = re.compile(r"^[a-z0-9](?:[a-z0-9._]*[a-z0-9])?$")
# Handles that would look official or confuse a search.
RESERVED_USERNAMES = frozenset(
    {
        "admin",
        "administrator",
        "plandit",
        "support",
        "help",
        "official",
        "staff",
        "team",
        "root",
        "system",
        "null",
        "me",
    }
)
INVITE_TOKEN_LENGTH = 22


def new_invite_token() -> str:
    """22 URL-safe characters (128 bits): an invite makes you friends in one tap, so it can't be guessed."""
    return secrets.token_urlsafe(16)


def clean_username(raw: str) -> str:
    """Lowercased, without a leading @ or spaces around it."""
    return raw.strip().lstrip("@").strip().lower()


def username_problem(handle: str) -> str | None:
    """Why a cleaned handle can't be used, in words for the app; None when it can."""
    if not USERNAME_MIN <= len(handle) <= USERNAME_MAX:
        return f"Use {USERNAME_MIN} to {USERNAME_MAX} characters."
    if not USERNAME_PATTERN.fullmatch(handle):
        return "Use letters, numbers, dots and underscores, starting and ending with a letter or number."
    if ".." in handle or "__" in handle:
        return "Don't use two dots or two underscores in a row."
    if handle in RESERVED_USERNAMES:
        return "That username isn't available."
    return None


class Username(models.Model):
    """The handle friends find you by. Choosing one is what makes you findable in search."""

    profile = models.OneToOneField(Profile, on_delete=models.CASCADE, primary_key=True, related_name="username")
    handle = models.CharField(max_length=USERNAME_MAX, unique=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    def __str__(self) -> str:
        return f"@{self.handle}"


class FriendRequestStatus(models.TextChoices):
    PENDING = "pending"
    ACCEPTED = "accepted"


class FriendRequest(models.Model):
    """A request from one person to another. Accepted means they're friends, whichever sent it.
    Declining, cancelling and unfriending delete the row, so either can ask again later."""

    from_profile = models.ForeignKey(Profile, on_delete=models.CASCADE, related_name="friend_requests_sent")
    to_profile = models.ForeignKey(Profile, on_delete=models.CASCADE, related_name="friend_requests_received")
    status = models.CharField(max_length=10, choices=FriendRequestStatus.choices, default=FriendRequestStatus.PENDING)
    created_at = models.DateTimeField(auto_now_add=True)
    accepted_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        constraints = [
            models.UniqueConstraint(fields=["from_profile", "to_profile"], name="one_request_per_pair"),
            models.CheckConstraint(condition=~Q(from_profile=models.F("to_profile")), name="no_request_to_self"),
        ]

    @staticmethod
    def between(a, b):
        """The request between two people, in either direction."""
        return FriendRequest.objects.filter(Q(from_profile=a, to_profile=b) | Q(from_profile=b, to_profile=a))


class FriendInvite(models.Model):
    """Each person's invite link (/f/<token>). Opening it in the app makes you friends at once:
    sending the link is the invitation. A new link replaces the old one."""

    profile = models.OneToOneField(Profile, on_delete=models.CASCADE, primary_key=True, related_name="friend_invite")
    token = models.CharField(max_length=INVITE_TOKEN_LENGTH, unique=True, default=new_invite_token)
    created_at = models.DateTimeField(auto_now_add=True)

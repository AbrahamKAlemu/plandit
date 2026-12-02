from django.urls import path

from .views import (
    AcceptInviteView,
    AcceptRequestView,
    FriendDetailView,
    FriendsView,
    InviteView,
    RequestDetailView,
    RequestsView,
    SearchView,
    UsernameView,
)

urlpatterns = [
    path("", FriendsView.as_view(), name="friends"),
    path("username/", UsernameView.as_view(), name="friends-username"),
    path("search/", SearchView.as_view(), name="friends-search"),
    path("requests/", RequestsView.as_view(), name="friend-requests"),
    path("requests/<int:request_id>/", RequestDetailView.as_view(), name="friend-request"),
    path("requests/<int:request_id>/accept/", AcceptRequestView.as_view(), name="friend-request-accept"),
    path("invite/", InviteView.as_view(), name="friend-invite"),
    path("invite/<str:token>/accept/", AcceptInviteView.as_view(), name="friend-invite-accept"),
    path("<str:username>/", FriendDetailView.as_view(), name="friend"),
]

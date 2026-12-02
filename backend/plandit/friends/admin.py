from django.contrib import admin

from .models import FriendInvite, FriendRequest, Username

admin.site.register(Username)
admin.site.register(FriendRequest)
admin.site.register(FriendInvite)

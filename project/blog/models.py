from __future__ import annotations

from django.contrib.auth.models import User
from django.db import models


class Category(models.Model):
    name = models.CharField(max_length=100, unique=True)
    slug = models.SlugField(max_length=100, unique=True)
    description = models.TextField(blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name_plural = "Categories"
        ordering = ["name"]

    def __str__(self):
        return self.name


class Tag(models.Model):
    name = models.CharField(max_length=50, unique=True)
    slug = models.SlugField(max_length=50, unique=True)

    class Meta:
        ordering = ["name"]

    def __str__(self):
        return self.name


class PostQuerySet(models.QuerySet):
    """Queryset helpers shared by the Post managers."""

    def published(self):
        """Return the posts that are publicly visible."""
        return self.filter(status=Post.Status.PUBLISHED, published_at__isnull=False)

    def featured(self):
        """Return the posts marked as featured."""
        return self.filter(is_featured=True)


class PostManager(models.Manager.from_queryset(PostQuerySet)):
    """Default manager with a drafts shortcut."""

    def drafts(self):
        """Return the posts that are still drafts."""
        return self.get_queryset().filter(status=Post.Status.DRAFT)


class PublishedManager(models.Manager.from_queryset(PostQuerySet)):
    """Manager that only exposes published posts."""

    def get_queryset(self):
        return super().get_queryset().filter(status=Post.Status.PUBLISHED)


class Post(models.Model):
    class Status(models.TextChoices):
        DRAFT = "draft", "Draft"
        PUBLISHED = "published", "Published"
        ARCHIVED = "archived", "Archived"

    class Priority(models.IntegerChoices):
        LOW = 1, "Low Priority"
        MEDIUM = 2, "Medium Priority"
        HIGH = 3, "High Priority"
        URGENT = 4, "Urgent"

    objects = PostManager()
    published = PublishedManager()

    title = models.CharField(max_length=200)
    slug = models.SlugField(max_length=200, unique=True)
    author = models.ForeignKey(
        User, on_delete=models.CASCADE, related_name="blog_posts"
    )
    category = models.ForeignKey(
        Category, on_delete=models.SET_NULL, null=True, related_name="posts"
    )
    tags = models.ManyToManyField(Tag, related_name="posts", blank=True)
    content = models.TextField()
    excerpt = models.TextField(max_length=300, blank=True)
    status = models.CharField(
        max_length=20, choices=Status.choices, default=Status.DRAFT
    )
    priority = models.IntegerField(choices=Priority.choices, default=Priority.MEDIUM)
    featured_image = models.ImageField(upload_to="blog/images/", blank=True, null=True)
    views_count = models.PositiveIntegerField(default=0)
    is_featured = models.BooleanField(default=False)
    published_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-published_at", "-created_at"]
        indexes = [
            models.Index(fields=["-published_at"]),
            models.Index(fields=["slug"]),
        ]

    def __str__(self):
        return self.title


class Comment(models.Model):
    class ModerationStatus(models.IntegerChoices):
        PENDING = 0, "Pending Review"
        APPROVED = 1, "Approved"
        REJECTED = 2, "Rejected"
        SPAM = 3, "Marked as Spam"

    post = models.ForeignKey(Post, on_delete=models.CASCADE, related_name="comments")
    author = models.ForeignKey(User, on_delete=models.CASCADE, related_name="comments")
    parent = models.ForeignKey(
        "self", on_delete=models.CASCADE, null=True, blank=True, related_name="replies"
    )
    content = models.TextField()
    is_approved = models.BooleanField(default=True)
    moderation_status = models.IntegerField(
        choices=ModerationStatus.choices, default=ModerationStatus.APPROVED
    )
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["created_at"]

    def __str__(self):
        return f"Comment by {self.author.username} on {self.post.title}"


class PostView(models.Model):
    post = models.ForeignKey(
        Post, on_delete=models.CASCADE, related_name="view_records"
    )
    user = models.ForeignKey(User, on_delete=models.CASCADE, null=True, blank=True)
    ip_address = models.GenericIPAddressField()
    viewed_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-viewed_at"]
        get_latest_by = "viewed_at"
        unique_together = [("post", "ip_address")]
        constraints = [
            models.UniqueConstraint(fields=["post", "user"], name="unique_post_user_view"),
        ]

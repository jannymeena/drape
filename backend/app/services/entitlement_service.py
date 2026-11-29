"""Who gets Pro: a paid subscription (App Store / Google Play / Stripe — all
of them set `users.subscription_tier`) or a grant still running (Invite &
Earn's free months, `users.pro_granted_until`). Every Pro gate reads
`is_pro`."""
from __future__ import annotations

from datetime import datetime, timezone
from typing import Optional

from app.db.models import User


def is_pro(user: User, *, now: Optional[datetime] = None) -> bool:
    if (user.subscription_tier or "free") == "pro":
        return True
    until = user.pro_granted_until
    return until is not None and until > (now or datetime.now(timezone.utc))

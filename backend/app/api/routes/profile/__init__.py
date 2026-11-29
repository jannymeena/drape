from fastapi import APIRouter

from app.api.routes.profile import hub, intelligence, measurements, setup, style

router = APIRouter(prefix="/profile", tags=["profile"])

router.include_router(setup.router)
router.include_router(measurements.router)
router.include_router(intelligence.router)
router.include_router(style.router)
router.include_router(hub.router)

#!/usr/bin/env python3
import json
import os
import shutil
from pathlib import Path
from typing import Any, Dict, Optional

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from builder_service import BuilderService, JobNotFoundError


class ImportRequest(BaseModel):
    source_image: str
    target_image: str
    source_type: str = "docker"
    pull_policy: str = "IfNotPresent"
    insecure: bool = False


class ContextSource(BaseModel):
    type: str
    url: Optional[str] = None
    ref: Optional[str] = None


class BuildRequest(BaseModel):
    target_image: str
    dockerfile: str
    context_source: ContextSource
    build_args: Dict[str, str] = Field(default_factory=dict)


IPFS_API = os.getenv("IPFS_API", "http://ipfs-api.image-p2p.svc.cluster.local:5001")
BUILDKIT_HOST = os.getenv("BUILDKIT_HOST", "tcp://127.0.0.1:1234")
JOBS_ROOT = os.getenv("JOBS_ROOT", "/var/lib/image-builder/jobs")
PUBLISH_IPNS = os.getenv("PUBLISH_IPNS", "false").lower() == "true"
IPNS_KEY = os.getenv("IPNS_KEY", "docker-registry")
DATABASE_URL = os.getenv("DATABASE_URL", "postgresql://image_p2p:image_p2p@postgres.image-p2p.svc.cluster.local:5432/image_p2p")

service = BuilderService(
    database_url=DATABASE_URL,
    ipfs_api=IPFS_API,
    jobs_root=JOBS_ROOT,
    buildkit_host=BUILDKIT_HOST,
    publish_ipns=PUBLISH_IPNS,
    ipns_key=IPNS_KEY,
)

app = FastAPI(title="Image Builder API", version="1.0.0")


@app.exception_handler(JobNotFoundError)
async def job_not_found_handler(_: Request, exc: JobNotFoundError) -> JSONResponse:
    return JSONResponse(status_code=404, content={"detail": f"Job not found: {exc.args[0]}"})


@app.get("/api/v1/health")
async def health() -> Dict[str, Any]:
    return service.health()


@app.post("/api/v1/images/import")
async def import_image(payload: ImportRequest) -> Dict[str, Any]:
    if payload.source_type != "docker":
        raise HTTPException(status_code=422, detail="Only source_type=docker is currently supported")
    job = service.create_job("import", payload.model_dump())
    service.run_import_async(job["job_id"], payload.model_dump())
    return {"job_id": job["job_id"], "type": "import", "status": "queued"}


@app.post("/api/v1/images/build")
async def build_image(request: Request) -> Dict[str, Any]:
    content_type = request.headers.get("content-type", "")

    if content_type.startswith("application/json"):
        body = BuildRequest.model_validate(await request.json())
        job = service.create_job("build", {"target_image": body.target_image, "mode": "git"})
        workspace = Path(JOBS_ROOT) / job["job_id"] / "input"
        workspace.mkdir(parents=True, exist_ok=True)
        dockerfile_path = workspace / "Dockerfile"
        dockerfile_path.write_text(body.dockerfile, encoding="utf-8")
        payload = {
            "target_image": body.target_image,
            "dockerfile_path": str(dockerfile_path),
            "dockerfile_name": "Dockerfile",
            "context_type": body.context_source.type,
            "context_url": body.context_source.url,
            "context_ref": body.context_source.ref,
            "build_args": body.build_args,
        }
        if body.context_source.type != "git":
            raise HTTPException(status_code=422, detail="application/json build requests currently require context_source.type=git")
        service.run_build_async(job["job_id"], payload)
        return {"job_id": job["job_id"], "type": "build", "status": "queued"}

    if content_type.startswith("multipart/form-data"):
        form = await request.form()
        target_image = str(form.get("target_image", "")).strip()
        if not target_image:
            raise HTTPException(status_code=400, detail="target_image is required")

        job = service.create_job("build", {"target_image": target_image, "mode": "upload"})
        workspace = Path(JOBS_ROOT) / job["job_id"] / "input"
        workspace.mkdir(parents=True, exist_ok=True)

        dockerfile_field = form.get("dockerfile")
        if dockerfile_field is None:
            raise HTTPException(status_code=400, detail="dockerfile is required")

        dockerfile_name = "Dockerfile"
        dockerfile_path = workspace / dockerfile_name
        if hasattr(dockerfile_field, "filename") and getattr(dockerfile_field, "filename", ""):
            dockerfile_name = Path(dockerfile_field.filename).name or "Dockerfile"
            dockerfile_path = workspace / dockerfile_name
            content = await dockerfile_field.read()
            dockerfile_path.write_bytes(content)
        else:
            dockerfile_path.write_text(str(dockerfile_field), encoding="utf-8")

        context_field = form.get("context")
        if context_field is None or not hasattr(context_field, "filename"):
            raise HTTPException(status_code=400, detail="context archive is required")
        context_path = workspace / Path(context_field.filename).name
        context_bytes = await context_field.read()
        context_path.write_bytes(context_bytes)

        build_args = {}
        raw_build_args = form.get("build_args")
        if raw_build_args:
            try:
                build_args = json.loads(str(raw_build_args))
            except json.JSONDecodeError as exc:
                raise HTTPException(status_code=400, detail=f"Invalid build_args JSON: {exc}") from exc

        payload = {
            "target_image": target_image,
            "dockerfile_path": str(dockerfile_path),
            "dockerfile_name": dockerfile_name,
            "context_type": "upload",
            "context_path": str(context_path),
            "context_archive": True,
            "build_args": build_args,
        }
        service.run_build_async(job["job_id"], payload)
        return {"job_id": job["job_id"], "type": "build", "status": "queued"}

    raise HTTPException(status_code=415, detail="Unsupported Content-Type")


@app.get("/api/v1/jobs/{job_id}")
async def get_job(job_id: str) -> Dict[str, Any]:
    return service.get_job(job_id)


@app.get("/api/v1/jobs/{job_id}/logs")
async def get_job_logs(job_id: str) -> Dict[str, Any]:
    return service.get_job_logs(job_id)


@app.get("/api/v1/images")
async def list_images() -> Dict[str, Any]:
    return service.list_images()


@app.get("/api/v1/images/resolve")
async def resolve_image(image: str) -> Dict[str, Any]:
    payload = service.get_image(image)
    if not payload:
        raise HTTPException(status_code=404, detail=f"Image not found: {image}")
    return payload


@app.get("/api/v1/images/{image_name:path}")
async def get_image(image_name: str) -> Dict[str, Any]:
    image = service.get_image(image_name)
    if not image:
        raise HTTPException(status_code=404, detail=f"Image not found: {image_name}")
    return image


@app.get("/api/v1/registry/layers/{digest:path}")
async def get_layer_mapping(digest: str) -> Dict[str, Any]:
    return service.get_layer_mapping(digest)


@app.delete("/api/v1/jobs/{job_id}")
async def delete_job(job_id: str) -> Dict[str, Any]:
    deleted = service.delete_job(job_id)
    return {"job_id": job_id, "deleted": deleted}

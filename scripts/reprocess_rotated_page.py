
import argparse
import json
from pathlib import Path

from PIL import Image

from src.database import get_connection
from src.paths import (
    from_project_relative,
    paddle_directory,
)
from src.ocr_paddle import PaddleOCREngine
from src.repository import (
    get_source_file,
    get_pages_for_source_file,
)


def main():
    parser = argparse.ArgumentParser(
        description="Reprocess a sideways PDF page."
    )

    parser.add_argument(
        "--source-file",
        type=int,
        required=True,
    )
    parser.add_argument(
        "--page",
        type=int,
        required=True,
    )
    parser.add_argument(
        "--rotation",
        type=int,
        choices=[90, 180, 270],
        default=90,
        help="Clockwise correction in degrees.",
    )
    parser.add_argument(
        "--device",
        choices=["cpu", "gpu"],
        default="gpu",
    )

    args = parser.parse_args()

    with get_connection() as connection:
        source = get_source_file(
            connection,
            source_file_id=args.source_file,
        )
        pages = get_pages_for_source_file(
            connection,
            source_file_id=args.source_file,
        )

    if source is None:
        raise ValueError("Source file not found.")

    page_matches = [
        p for p in pages if p[1] == args.page
    ]

    if len(page_matches) != 1:
        raise ValueError("Page not found.")

    page_id, source_page, _, image_path = (
        page_matches[0]
    )

    filename = source[2]
    original_path = from_project_relative(
        image_path
    )

    # Keep all candidate artifacts separate
    # from the existing production OCR.
    output_dir = (
        paddle_directory(filename)
        / "rotation_candidates"
        / f"page_{source_page:04d}"
        / f"cw_{args.rotation}"
    )

    output_dir.mkdir(
        parents=True,
        exist_ok=True,
    )

    rotated_path = output_dir / "rotated.png"
    json_path = output_dir / "ocr.json"
    text_path = output_dir / "ocr.txt"
    manifest_path = output_dir / "manifest.json"

    # Refuse to overwrite candidate OCR results.
    if any(
        p.exists()
        for p in (
            rotated_path,
            json_path,
            text_path,
            manifest_path,
        )
    ):
        raise FileExistsError(
            "Candidate output already exists: "
            f"{output_dir}"
        )

    # PIL rotates counterclockwise for positive
    # angles. Negate for clockwise rotation.
    with Image.open(original_path) as image:
        rotated = image.rotate(
            -args.rotation,
            expand=True,
        )
        rotated.save(rotated_path)

    engine = PaddleOCREngine(
        lang="en",
        device=args.device,
    )

    regions = engine.recognize_page(
        image_path=rotated_path,
        json_output_path=json_path,
        text_output_path=text_path,
    )

    manifest = {
        "source_file_id": args.source_file,
        "page_id": page_id,
        "source_page_number": source_page,
        "original_image_path": str(
            original_path
        ),
        "rotated_image_path": str(
            rotated_path
        ),
        "rotation_clockwise": args.rotation,
        "ocr_json_path": str(json_path),
        "region_count": len(regions),
        "status": "candidate",
    }

    manifest_path.write_text(
        json.dumps(
            manifest,
            indent=2,
        ),
        encoding="utf-8",
    )

    print("OCR candidate created.")
    print(f"Page ID: {page_id}")
    print(f"Regions: {len(regions)}")
    print(f"Output: {output_dir}")
    print("Database unchanged.")


if __name__ == "__main__":
    main()


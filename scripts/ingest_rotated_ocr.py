
import argparse
import json
from pathlib import Path

from src.database import get_connection
from src.paths import to_project_relative
from src.repository import (
    insert_ocr_region,
    insert_token,
)
from src.tokenize import tokenize_regions
from scripts.ingest_ocr import (
    contains_chinese,
    PADDLEOCR_VERSION,
    PADDLEPADDLE_VERSION,
    PADDLE_PARAMETERS,
)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--candidate",
        type=Path,
        required=True,
        help="Directory containing the rotated OCR candidate",
    )
    args = parser.parse_args()

    directory = args.candidate.resolve()
    manifest_path = directory / "manifest.json"
    json_path = directory / "ocr.json"
    image_path = directory / "rotated.png"

    for path in (manifest_path, json_path, image_path):
        if not path.is_file():
            raise FileNotFoundError(path)

    manifest = json.loads(
        manifest_path.read_text(encoding="utf-8")
    )
    regions = json.loads(
        json_path.read_text(encoding="utf-8")
    )

    if not isinstance(regions, list):
        raise ValueError("OCR JSON must contain a list.")

    for region in regions:
        if "paddle_parts" not in region:
            raise ValueError(
                "Missing paddle_parts in OCR region."
            )

    tokens = [
        token
        for token in tokenize_regions(regions)
        if not contains_chinese(str(token["raw_token"]))
    ]

    tokens_by_region = {}
    for token in tokens:
        tokens_by_region.setdefault(
            token["region_index"], []
        ).append(token)

    page_id = int(manifest["page_id"])
    source_file_id = int(manifest["source_file_id"])
    page_number = int(manifest["source_page_number"])
    rotation = int(manifest["rotation_clockwise"])

    if rotation not in (90, 180, 270):
        raise ValueError("Invalid rotation.")

    json_relative = to_project_relative(json_path)
    image_relative = to_project_relative(image_path)

    parameters = {
        **PADDLE_PARAMETERS,
        "rotation_clockwise": rotation,
        "reprocessing": True,
    }

    with get_connection() as connection:
        with connection.cursor() as cursor:
            # Verify page identity.
            cursor.execute(
                """
                SELECT page_type
                FROM page
                WHERE page_id = %s
                  AND source_file_id = %s
                  AND source_page_number = %s
                FOR UPDATE
                """,
                (page_id, source_file_id, page_number),
            )
            row = cursor.fetchone()

            if row is None:
                raise ValueError("Manifest/page mismatch.")

            if row[0] != "appendix":
                raise ValueError(
                    f"Page type is {row[0]!r}, not appendix."
                )

            # Avoid ingesting the same artifact twice.
            cursor.execute(
                """
                SELECT ocr_run_id
                FROM ocr_run
                WHERE page_id = %s
                  AND engine = 'paddleocr'
                  AND raw_output_path = %s
                """,
                (page_id, json_relative),
            )

            if cursor.fetchone():
                raise ValueError(
                    "This OCR candidate was already ingested."
                )

            # New OCR run starts INACTIVE.
            cursor.execute(
                """
                INSERT INTO ocr_run (
                    page_id,
                    engine,
                    engine_version,
                    framework_version,
                    model_name,
                    language,
                    parameters,
                    raw_output_path,
                    input_image_path,
                    is_active
                )
                VALUES (
                    %s, 'paddleocr', %s, %s,
                    %s, 'en', %s, %s, %s, FALSE
                )
                RETURNING ocr_run_id
                """,
                (
                    page_id,
                    PADDLEOCR_VERSION,
                    PADDLEPADDLE_VERSION,
                    "default English pipeline",
                    json.dumps(parameters),
                    json_relative,
                    image_relative,
                ),
            )
            ocr_run_id = cursor.fetchone()[0]

        for region in regions:
            region_id = insert_ocr_region(
                connection,
                ocr_run_id=ocr_run_id,
                region=region,
            )

            for token in tokens_by_region.get(
                region["region_index"], []
            ):
                insert_token(
                    connection,
                    region_id=region_id,
                    token=token,
                )

        connection.commit()

    print(f"Created inactive OCR run: {ocr_run_id}")
    print(f"Regions: {len(regions)}")
    print(f"Tokens: {len(tokens)}")
    print("Original OCR and reviews preserved.")


if __name__ == "__main__":
    main()


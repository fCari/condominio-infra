# Knowledge Base (Self-Managed vector store: S3 Vectors) + Titan Text Embeddings V2.
locals {
  embedding_model_arn = "arn:aws:bedrock:${var.region}::foundation-model/amazon.titan-embed-text-v2:0"
  dimensions          = 1024
}

resource "aws_s3vectors_vector_bucket" "this" {
  vector_bucket_name = "${var.name}-vectors-${var.account_id}"
}

resource "aws_s3vectors_index" "this" {
  vector_bucket_name = aws_s3vectors_vector_bucket.this.vector_bucket_name
  index_name         = "${var.name}-docs"
  data_type          = "float32"
  dimension          = local.dimensions
  distance_metric    = "cosine"

  # Bedrock guarda el texto del chunk en esta clave; debe ser no filtrable (límite de 2 KB de metadata filtrable).
  metadata_configuration {
    non_filterable_metadata_keys = ["AMAZON_BEDROCK_TEXT"]
  }
}

data "aws_iam_policy_document" "kb_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:bedrock:${var.region}:${var.account_id}:knowledge-base/*"]
    }
  }
}

resource "aws_iam_role" "kb" {
  name               = "${var.name}-kb-role"
  assume_role_policy = data.aws_iam_policy_document.kb_trust.json
}

data "aws_iam_policy_document" "kb" {
  statement {
    sid       = "EmbeddingModel"
    actions   = ["bedrock:InvokeModel"]
    resources = [local.embedding_model_arn]
  }
  statement {
    sid       = "ListDocsPrefix"
    actions   = ["s3:ListBucket"]
    resources = [var.docs_bucket_arn]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["docs/vigentes/*", "docs/vigentes"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceAccount"
      values   = [var.account_id]
    }
  }
  statement {
    sid       = "ReadCurrentDocs"
    actions   = ["s3:GetObject"]
    resources = ["${var.docs_bucket_arn}/docs/vigentes/*"]
  }
  statement {
    sid = "VectorIndex"
    actions = [
      "s3vectors:GetIndex", "s3vectors:PutVectors", "s3vectors:GetVectors",
      "s3vectors:ListVectors", "s3vectors:QueryVectors", "s3vectors:DeleteVectors",
    ]
    resources = [aws_s3vectors_index.this.index_arn]
  }
}

resource "aws_iam_role_policy" "kb" {
  name   = "kb-access"
  role   = aws_iam_role.kb.id
  policy = data.aws_iam_policy_document.kb.json
}

# IAM es eventualmente consistente: evita que la KB falle al validar el rol recién creado.
resource "time_sleep" "iam_propagation" {
  depends_on      = [aws_iam_role_policy.kb]
  create_duration = "30s"
}

resource "aws_bedrockagent_knowledge_base" "this" {
  name     = "${var.name}-kb"
  role_arn = aws_iam_role.kb.arn

  knowledge_base_configuration {
    type = "VECTOR"
    vector_knowledge_base_configuration {
      embedding_model_arn = local.embedding_model_arn
      embedding_model_configuration {
        bedrock_embedding_model_configuration {
          dimensions          = local.dimensions
          embedding_data_type = "FLOAT32"
        }
      }
    }
  }

  storage_configuration {
    type = "S3_VECTORS"
    s3_vectors_configuration {
      index_arn = aws_s3vectors_index.this.index_arn
    }
  }

  depends_on = [time_sleep.iam_propagation]
}

# Chunking fixed-size de 300 tokens con 20 % de solapamiento:
#  - las normas son textos cortos y por secciones: chunks pequeños devuelven la regla concreta (menos ruido, menos tokens a Nova Lite = menor costo);
#  - 20 % de solape (60 tokens) evita cortar una regla (p. ej. "No, de lunes a sábado...") entre dos fragmentos.
resource "aws_bedrockagent_data_source" "docs" {
  knowledge_base_id    = aws_bedrockagent_knowledge_base.this.id
  name                 = "${var.name}-docs-vigentes"
  data_deletion_policy = "RETAIN"

  data_source_configuration {
    type = "S3"
    s3_configuration {
      bucket_arn         = var.docs_bucket_arn
      inclusion_prefixes = ["docs/vigentes/"] # nunca indexa docs/historico/
    }
  }

  vector_ingestion_configuration {
    chunking_configuration {
      chunking_strategy = "FIXED_SIZE"
      fixed_size_chunking_configuration {
        max_tokens         = var.chunk_tokens
        overlap_percentage = var.chunk_overlap
      }
    }
  }
}

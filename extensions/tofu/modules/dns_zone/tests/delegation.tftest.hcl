# Offline test (make tofu-test): a mocked AWS provider, no credential, no call. The parent zone may be a
# production zone: the module must write exactly one NS record there, and nothing else.

mock_provider "aws" {
  mock_data "aws_route53_zone" {
    defaults = {
      zone_id = "ZPARENTMOCK"
    }
  }
  mock_resource "aws_route53_zone" {
    defaults = {
      zone_id      = "ZCHILDMOCK"
      name_servers = ["ns-1.example.net", "ns-2.example.net", "ns-3.example.net", "ns-4.example.net"]
    }
  }
}

variables {
  zone_name        = "lab.example.org"
  parent_zone_name = "example.org"
}

run "one_ns_record_in_the_parent" {
  command = plan

  assert {
    condition     = length(aws_route53_record.delegation) == 1
    error_message = "Exactly one record is written in the parent zone."
  }
  assert {
    condition     = aws_route53_record.delegation[0].zone_id == "ZPARENTMOCK"
    error_message = "The record goes into the parent zone found by name."
  }
  assert {
    condition     = aws_route53_record.delegation[0].type == "NS" && aws_route53_record.delegation[0].name == "lab.example.org"
    error_message = "The record is the NS delegation of the sub-zone, nothing else."
  }
  assert {
    condition     = aws_route53_record.delegation[0].allow_overwrite == false
    error_message = "An existing record of the parent zone is never taken over."
  }
}

run "no_parent_no_record" {
  command = plan

  variables {
    parent_zone_name = ""
  }

  assert {
    condition     = length(aws_route53_record.delegation) == 0
    error_message = "Without a parent zone, nothing is written outside the sub-zone."
  }
}

run "a_zone_outside_its_parent_is_refused" {
  command = plan

  variables {
    zone_name = "lab.other.org"
  }

  expect_failures = [aws_route53_record.delegation]
}

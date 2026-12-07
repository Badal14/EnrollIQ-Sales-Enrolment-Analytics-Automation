"""EnrollIQ Phase 03: clean raw leads, validate and explore.
Place this script in the project's Python folder and run from project root.
The original raw and cleaned CSVs and MySQL tables are never overwritten.
"""
from pathlib import Path
import argparse
import pandas as pd
import matplotlib.pyplot as plt
import seaborn as sns


def main(root):
    raw_path = root / 'data' / 'raw' / 'leads_raw.csv'
    clean_dir = root / 'data' / 'cleaned'
    output = root / 'reports' / 'phase03'
    output.mkdir(parents=True, exist_ok=True)

    # 1. Load raw data, preserving leading zeros in phone numbers.
    raw = pd.read_csv(raw_path, dtype={'phone': 'string', 'email': 'string'})
    df = raw.copy()
    print('Raw shape:', raw.shape)
    print('Exact duplicate rows:', raw.duplicated().sum())
    print('Repeated lead IDs:', raw.duplicated('lead_id').sum())
    print('\nMissing values before cleaning:\n', raw.isna().sum())

    # 2. Standardize text using the business vocabulary.
    cities = ['Pune', 'Mumbai', 'Bengaluru', 'Hyderabad', 'Delhi', 'Chennai', 'Ahmedabad', 'Kolkata']
    sources = ['Google Ads', 'Instagram', 'Facebook', 'LinkedIn', 'Website', 'Referral', 'Webinar', 'College Seminar', 'Walk-in', 'Organic Search']
    for col, allowed in [('city', cities), ('lead_source', sources)]:
        mapping = {v.casefold(): v for v in allowed}
        normalized = df[col].str.strip().str.casefold().map(mapping)
        if normalized.isna().any():
            raise ValueError(f'Unknown or missing values in {col}; inspect raw data.')
        df[col] = normalized
    df['student_name'] = df['student_name'].str.strip()
    df['email'] = df['email'].str.strip().str.lower().replace('', pd.NA)
    df['phone'] = df['phone'].str.strip().replace('', pd.NA)

    # 3. Parse dates; missing optional dates remain missing.
    dates = ['lead_date', 'last_contact_date', 'next_followup_date']
    for col in dates:
        df[col] = pd.to_datetime(df[col], format='%Y-%m-%d', errors='raise')
    for col in ['lead_id', 'course_id', 'counsellor_id']:
        numbers = pd.to_numeric(df[col], errors='raise')
        if numbers.isna().any() or (numbers % 1 != 0).any() or (numbers <= 0).any():
            raise ValueError(f'Invalid IDs in {col}')
        df[col] = numbers.astype('int64')

    # 4. Resolve duplicate leads: prefer the most complete row.
    # Stop on contradictory non-null values rather than guessing.
    duplicates = df[df.duplicated('lead_id', keep=False)]
    conflicts = duplicates.groupby('lead_id').nunique(dropna=True).gt(1).any(axis=1)
    if conflicts.any():
        duplicates[duplicates['lead_id'].isin(conflicts[conflicts].index)].to_csv(output / 'duplicate_conflicts.csv', index=False)
        raise ValueError('Conflicting duplicate records. Review duplicate_conflicts.csv.')
    df['_completeness'] = df.notna().sum(axis=1)
    df = (df.sort_values('_completeness', ascending=False, kind='stable')
          .drop_duplicates('lead_id', keep='first')
          .drop(columns='_completeness').sort_values('lead_id').reset_index(drop=True))

    # 5. Validate required columns, allowed statuses, dates and relationships.
    counsellors = pd.read_csv(clean_dir / 'counsellors.csv', parse_dates=['joining_date'])
    courses = pd.read_csv(clean_dir / 'courses.csv')
    enrolments = pd.read_csv(clean_dir / 'enrolments.csv', parse_dates=['enrolment_date'])
    required = ['lead_id', 'student_name', 'city', 'lead_source', 'course_id', 'counsellor_id', 'lead_date', 'lead_status']
    statuses = ['New', 'Contacted', 'Qualified', 'Negotiation', 'Enrolled', 'Lost']
    checks = {
        'Required fields present': not df[required].isna().any().any(),
        'Unique lead IDs': df['lead_id'].is_unique,
        'Valid statuses': df['lead_status'].isin(statuses).all(),
        'Valid course IDs': df['course_id'].isin(courses['course_id']).all(),
        'Valid counsellor IDs': df['counsellor_id'].isin(counsellors['counsellor_id']).all(),
        'Lead dates in dataset period': df['lead_date'].between('2025-01-01', '2026-11-30').all(),
        'Valid contact dates': not (df['last_contact_date'] < df['lead_date']).any(),
        'Valid follow-up dates': not ((df['next_followup_date'] < df['lead_date']) | (df['next_followup_date'] < df['last_contact_date'])).any(),
        'Enrolled leads match enrolments': set(df.loc[df['lead_status'].eq('Enrolled'), 'lead_id']) == set(enrolments['lead_id']),
        'Unique enrolment lead IDs': enrolments['lead_id'].is_unique,
    }
    joined = df.merge(counsellors[['counsellor_id','joining_date']], on='counsellor_id', how='left')
    checks['Counsellor active on lead date'] = (joined['lead_date'] >= joined['joining_date']).all()
    joined = enrolments.merge(df[['lead_id','lead_date']], on='lead_id', how='left')
    checks['Enrolment dates valid'] = ((joined['enrolment_date'] >= joined['lead_date']) & (joined['enrolment_date'] <= pd.Timestamp('2026-11-30'))).all()
    check_report = pd.Series(checks, name='passed').rename_axis('check')
    check_report.to_csv(output / 'validation_checks.csv')
    if not all(checks.values()):
        raise ValueError('Validation failed. See validation_checks.csv.')

    # 6. Data quality reporting and safe export.
    report = pd.DataFrame({'missing_before': raw.isna().sum(), 'missing_after': df.isna().sum(), 'missing_after_pct': (df.isna().mean()*100).round(2)})
    report.to_csv(output / 'data_quality_report.csv', index_label='column')
    df.to_csv(clean_dir / 'leads_phase03.csv', index=False, date_format='%Y-%m-%d')
    print('\nClean shape:', df.shape)
    print('Duplicate lead IDs removed:', len(raw)-len(df))
    print('\nData quality report:\n', report.to_string())
    print('\nValidation checks passed:', sum(checks.values()), '/', len(checks))

    # 7. Exploratory analysis (current lead statuses, not historical funnel).
    df['is_enrolled'] = df['lead_status'].eq('Enrolled').astype(int)
    status_summary = df['lead_status'].value_counts().reindex(statuses, fill_value=0)
    source_summary = df.groupby('lead_source').agg(total_leads=('lead_id','size'), enrolments=('is_enrolled','sum'))
    source_summary['conversion_rate_pct'] = (100*source_summary['enrolments']/source_summary['total_leads']).round(2)
    source_summary = source_summary.sort_values('conversion_rate_pct', ascending=False)
    monthly = df.groupby(df['lead_date'].dt.to_period('M')).size()
    status_summary.to_csv(output / 'lead_status_summary.csv', header=['total_leads'])
    source_summary.to_csv(output / 'lead_source_summary.csv')
    monthly.to_csv(output / 'monthly_leads.csv', header=['total_leads'])
    sns.set_theme(style='whitegrid')
    plt.figure(figsize=(9,5))
    status_summary.plot(kind='bar'); plt.title('Current lead status'); plt.ylabel('Leads'); plt.xticks(rotation=25); plt.tight_layout(); plt.savefig(output / 'lead_status.png', dpi=160); plt.close()
    plt.figure(figsize=(9,5))
    source_summary['conversion_rate_pct'].sort_values().plot(kind='barh'); plt.title('Conversion rate by lead source'); plt.xlabel('Conversion rate (%)'); plt.tight_layout(); plt.savefig(output / 'source_conversion.png', dpi=160); plt.close()
    plt.figure(figsize=(10,5))
    plt.plot(monthly.index.to_timestamp(), monthly.values, marker='o'); plt.title('Monthly student enquiries'); plt.ylabel('Leads'); plt.xticks(rotation=35); plt.tight_layout(); plt.savefig(output / 'monthly_leads.png', dpi=160); plt.close()
    print('\nOverall conversion rate:', round(100*df['is_enrolled'].mean(), 2), '%')
    print('\nLead source analysis:\n', source_summary.to_string())
    print('\nReports saved in:', output)

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parent.parent)
    main(parser.parse_args().root)

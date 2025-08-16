import re

def clean_file(input_file, output_file):
    with open(input_file, 'r') as f:
        content = f.read()
    
    # Extract imports
    imports = re.findall(r'^import\s+.*?;', content, re.MULTILINE)
    
    # Extract class definitions
    classes = re.findall(r'class\s+\w+.*?\{.*?\}', content, re.DOTALL)
    
    # Extract main function
    main_func = re.search(r'void\s+main\s*\(\s*\)\s*\{.*?\}', content, re.DOTALL)
    
    # Write cleaned content
    with open(output_file, 'w') as f:
        # Write imports
        f.write('// Imports\n')
        for imp in sorted(set(imports)):  # Remove duplicates
            f.write(imp + '\n')
        f.write('\n')
        
        # Write main function
        if main_func:
            f.write('// Main function\n')
            f.write(main_func.group(0) + '\n\n')
        
        # Write classes
        f.write('// Class definitions\n')
        for cls in classes:
            # Fix common issues in class definitions
            cls = re.sub(r'\bconst\s+\w+\s*\(', 'const ', cls)  # Fix const constructors
            f.write(cls + '\n\n')
        
        # Add missing closing brace if needed
        brace_count = content.count('{')
        close_brace_count = content.count('}')
        if brace_count > close_brace_count:
            f.write('// Added missing closing brace\n}\n')

if __name__ == '__main__':
    input_file = '/Users/briansculley/Desktop/HockeyStatsApp_Full/CoreApp/lib/main.dart.backup'
    output_file = '/Users/briansculley/Desktop/HockeyStatsApp_Full/CoreApp/lib/main.dart'
    clean_file(input_file, output_file)
    print(f'Cleaned file written to {output_file}')

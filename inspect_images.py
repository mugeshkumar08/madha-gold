import os
from PIL import Image

def inspect_image(path):
    if not os.path.exists(path):
        print(f"{path} not found")
        return
    img = Image.open(path)
    print(f"File: {os.path.basename(path)}")
    print(f"  Format: {img.format}")
    print(f"  Size: {img.size}")
    print(f"  Mode: {img.mode}")
    
    # Try to find the bounding box of the non-transparent contents
    if img.mode == 'RGBA':
        bbox = img.getbbox()
        print(f"  Content BBox: {bbox}")
    else:
        print("  Not RGBA, cannot easily determine content bounding box without thresholding.")
        
inspect_image(r"d:\gold_expense_app\assets\logo\logo.png")
inspect_image(r"d:\gold_expense_app\assets\logo\logo1.jpeg")
